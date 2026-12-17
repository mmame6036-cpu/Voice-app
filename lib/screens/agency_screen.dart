import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'vip_screen.dart';

bool _gt(num a, num b) {
  return a.compareTo(b).sign == 1;
}

bool _lt(num a, num b) {
  return a.compareTo(b).sign == -1;
}

bool _gte(num a, num b) {
  return a.compareTo(b).sign != -1;
}

dynamic _d(Object? v) {
  return v;
}

class AgencyScreen extends StatefulWidget {
  final int userNumericId;

  const AgencyScreen({
    super.key,
    this.userNumericId = 0,
  });

  @override
  State<AgencyScreen> createState() => _AgencyScreenState();
}

class _AgencyScreenState extends State<AgencyScreen> {
  final User? _currentUser = FirebaseAuth.instance.currentUser;
  final TextEditingController _agencyNameController = TextEditingController();
  final TextEditingController _agencyPhoneController = TextEditingController();
  final TextEditingController _joinAgencyIdController = TextEditingController();
  final TextEditingController _hostIdController = TextEditingController();
  final TextEditingController _payoutAccountController = TextEditingController();

  bool _isLoading = false;
  bool _isCreatingAgency = false;
  bool _isMigratingId = false;
  String _selectedCountry = "Ethiopia 🇪🇹";
  String _selectedPayoutMethod = "Binance Pay (USDT)";

  static const int _pointsPerUsd = 10000;
  static const String _inviteBaseUrl = "https://nilevoiceapp.web.app/join";
  static const String kAdminWhatsapp = "+251993105987";
  static const String kAdminTelegram = "@kediroumer";

  static const List<String> _countries = [
    "Ethiopia 🇪🇹",
    "Saudi Arabia 🇸🇦",
    "UAE 🇦🇪",
    "Kuwait 🇰🇼",
    "Qatar 🇶🇦",
    "Bahrain 🇧🇭",
    "Oman 🇴🇲",
    "USA 🇺🇸",
    "UK 🇬🇧",
    "Other 🌍",
  ];

  static const Color kBgColor = Color(0xFFF3F5F7);
  static const Color kTealGreen = Color(0xFF00C875);
  static const Color kCyanBlue = Color(0xFF00B4D8);
  static const Color kMintCardStart = Color(0xFFDDF7EE);
  static const Color kMintCardEnd = Color(0xFFE2F4FC);
  static const Color kOverviewTileBg = Color(0xFFEEF9F6);
  static const Color kTextDark = Color(0xFF182026);
  static const Color kTextMuted = Color(0xFF7A869A);
  static const Color kCoralRed = Color(0xFFFF5252);
  static const Color kPurpleBannerStart = Color(0xFFC239B3);
  static const Color kPurpleBannerEnd = Color(0xFF7B2CBF);
  static const Color kOrangeCardStart = Color(0xFFF39C12);
  static const Color kOrangeCardEnd = Color(0xFFE67E22);

  final List<Map<String, dynamic>> _tiers = const [
    {'grade': 'D', 'min': 0, 'max': 2000000, 'rate': 0.04, 'nextRate': 0.08, 'color': Color(0xFF2563EB)},
    {'grade': 'C', 'min': 2000000, 'max': 5000000, 'rate': 0.08, 'nextRate': 0.12, 'color': Color(0xFF78350F)},
    {'grade': 'B', 'min': 5000000, 'max': 15000000, 'rate': 0.12, 'nextRate': 0.15, 'color': Color(0xFF16A34A)},
    {'grade': 'A', 'min': 15000000, 'max': 50000000, 'rate': 0.15, 'nextRate': 0.20, 'color': Color(0xFFDC2626)},
    {'grade': 'S', 'min': 50000000, 'max': 50000000, 'rate': 0.25, 'nextRate': 0.25, 'color': Color(0xFFD97706)},
  ];

  @override
  void dispose() {
    _agencyNameController.dispose();
    _agencyPhoneController.dispose();
    _joinAgencyIdController.dispose();
    _hostIdController.dispose();
    _payoutAccountController.dispose();
    super.dispose();
  }

  String _buildHostInviteLink(String agencyId) {
    return "$_inviteBaseUrl?hostRef=$agencyId";
  }

  String _buildAgentInviteLink(String agencyId) {
    return "$_inviteBaseUrl?agentRef=$agencyId";
  }

  Map<String, dynamic> _parseInviteInput(String rawInput) {
    final String text = rawInput.trim();
    String extractedId = "";
    bool isSubAgentInvite = false;

    if (text.contains("agentRef=")) {
      isSubAgentInvite = true;
      final parts = text.split("agentRef=");
      if (_gt(parts.length, 1)) {
        final match = RegExp(r'\d+').firstMatch(parts[1]);

if (match != null) {
          extractedId = match.group(0) ?? "";
        }
      }
    } else if (text.contains("hostRef=")) {
      isSubAgentInvite = false;
      final parts = text.split("hostRef=");
      if (_gt(parts.length, 1)) {
        final match = RegExp(r'\d+').firstMatch(parts[1]);
        if (match != null) {
          extractedId = match.group(0) ?? "";
        }
      }
    } else {
      final match = RegExp(r'\d+').firstMatch(text);
      if (match != null) {
        extractedId = match.group(0) ?? "";
      }
    }

    return {
      'agencyId': extractedId,
      'isSubAgent': isSubAgentInvite,
    };
  }

  String _fmtNum(num val, {int decimals = 1}) {
    final double d = val.toDouble();
    bool isWhole = false;
    if (d == d.roundToDouble()) {
      if (decimals == 0) {
        isWhole = true;
      }
    }
    final String fixed =
        isWhole ? d.toInt().toString() : d.toStringAsFixed(decimals);
    final parts = fixed.split('.');
    final reg = RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))');
    final formattedInt = parts[0].replaceAllMapped(reg, (m) {
      return '${m[1]},';
    });
    if (_gt(parts.length, 1)) {
      if (_gt(decimals, 0)) {
        if (parts[1] == '0') return formattedInt;
        return '$formattedInt.${parts[1]}';
      }
    }
    return formattedInt;
  }

  Map<String, dynamic> _getTierForPoints(int points) {
    for (final t in _tiers) {
      if (_lt(points, (t['max'] as num).toInt())) {
        return t;
      }
    }
    return _tiers.last;
  }

  void _copyText(String value, String label) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text("$label copied: $value"),
        backgroundColor: kTextDark,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  ImageProvider? _resolveAvatarProvider(String url) {
    final String clean = url.trim();
    if (clean.isEmpty) return null;
    if (clean.startsWith('data:image')) {
      try {
        final int commaIdx = clean.indexOf(',');
        if (commaIdx != -1) {
          final Uint8List bytes = base64Decode(clean.substring(commaIdx + 1));
          return MemoryImage(bytes);
        }
      } catch (_) {
        return null;
      }
    }
    if (clean.startsWith('http://') || clean.startsWith('https://')) {
      return NetworkImage(clean);
    }
    return null;
  }

  Widget _coinBadge() {
    return Container(
      width: 17,
      height: 17,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [Color(0xFF00D2FF), Color(0xFF00C875)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: const Center(
        child: Text(
          "N",
          style: TextStyle(
            color: Colors.white,
            fontSize: 10,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }

  Future<void> _sendAgencyFormToAgentMessages({
    required String targetAgencyId,
    required String targetAgencyName,
    required String ownerUid,
    required String formType, // 'agency_join_form' or 'sub_agency_form'
    required String requestId,
    required String applicantUid,
    required int applicantNumericId,
    required String applicantName,
    required String phone,
    required String country,
    String subAgencyId = '',
    String subAgencyName = '',
    bool isSubAgentInvite = false,
  }) async {
    final db = FirebaseFirestore.instance;
    final applicantSnap = await db.collection('users').doc(applicantUid).get();
    final appData = applicantSnap.data() ?? {};
    final String appAvatar =
        (appData['avatarUrl'] ?? appData['photoURL'] ?? '').toString();

    final ownerSnap = await db.collection('users').doc(ownerUid).get();
    final ownerData = ownerSnap.data() ?? {};
    final String ownerName =
        (ownerData['name'] ?? ownerData['nickname'] ?? targetAgencyName)
            .toString();
    final String ownerAvatar =
        (ownerData['avatarUrl'] ?? ownerData['photoURL'] ?? '').toString();

    final ids = [applicantUid, ownerUid]..sort();
    final String chatId = "${ids[0]}_${ids[1]}";
    final String summaryText = formType == 'sub_agency_form'
        ? "🏢 Sub-Agency Request: $subAgencyName ($applicantName • ID: $applicantNumericId)"
        : "📋 Host Join Form: $applicantName (ID: $applicantNumericId) → $targetAgencyName";

    final chatRef = db.collection('direct_chats').doc(chatId);
    await chatRef.collection('messages').add({
      'senderUid': applicantUid,
      'type': formType,
      'requestId': requestId,
      'agencyId': targetAgencyId,
      'agencyName': targetAgencyName,
      'subAgencyId': subAgencyId,
      'subAgencyName': subAgencyName,
      'isSubAgentInvite': isSubAgentInvite,
      'ownerUid': ownerUid,
      'applicantUid': applicantUid,
      'applicantNumericId': applicantNumericId,
      'applicantName': applicantName,
      'phone': phone,
      'country': country,
      'formStatus': 'PENDING',
      'text': summaryText,
      'timestamp': FieldValue.serverTimestamp(),
    });

    await chatRef.set({
      'participants': [applicantUid, ownerUid],
      'participantNames': {
        applicantUid: applicantName,
        ownerUid: ownerName,
      },
      'participantAvatars': {
        applicantUid: appAvatar,
        ownerUid: ownerAvatar,
      },
      'lastMessage': summaryText,
      'updatedAt': FieldValue.serverTimestamp(),
      'unreadCounts': {
        ownerUid: FieldValue.increment(1),
        applicantUid: 0,
      },
    }, SetOptions(merge: true));
  }

  void _showJoinAgencyDialog({required int myNumericId}) {
    _joinAgencyIdController.clear();
    final fullNameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    String selectedJoinCountry = "Ethiopia 🇪🇹";
    bool isJoining = false;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              title: const Text(
                "Join Agency Form",
                style:
                    TextStyle(fontWeight: FontWeight.bold, color: kTextDark),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      "Enter Agent ID / Invite Link and your details. The Agent will receive your form in Messages with Agree / Reject buttons:",
                      style: TextStyle(fontSize: 12.5, color: kTextMuted),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _joinAgencyIdController,
                      decoration: InputDecoration(
                        labelText: "Agent / Agency ID or Link *",
                        hintText: "e.g. 100083",
                        hintStyle: const TextStyle(fontSize: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: fullNameCtrl,
                      decoration: InputDecoration(
                        labelText: "Your Full Name *",
                        hintText: "Enter your full name",
                        hintStyle: const TextStyle(fontSize: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                        labelText: "Phone / WhatsApp / Telegram *",
                        hintText: "e.g. +251911223344",
                        hintStyle: const TextStyle(fontSize: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.black38),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: selectedJoinCountry,
                          isExpanded: true,
                          items: _countries.map((c) {
                            return DropdownMenuItem<String>(
                              value: c,
                              child: Text(c, style: const TextStyle(fontSize: 13)),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setDialogState(() {
                                selectedJoinCountry = val;
                              });
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                  },
                  child:
                      const Text("Cancel", style: TextStyle(color: kTextMuted)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kTealGreen,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: isJoining
                      ? null
                      : () async {
                          final parsed = _parseInviteInput(
                              _joinAgencyIdController.text);
                          final String enteredAgencyId =
                              (parsed['agencyId'] ?? '').toString();
                          final bool isSubAgentLink =
                              parsed['isSubAgent'] == true;
                          final String fullName = fullNameCtrl.text.trim();
                          final String phone = phoneCtrl.text.trim();

                          if (enteredAgencyId.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text("Please enter Agent ID.")),
                            );
                            return;
                          }
                          if (fullName.isEmpty || phone.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text(
                                      "Please enter your Full Name and Phone.")),
                            );
                            return;
                          }
                          if (_currentUser == null) return;

                          setDialogState(() {
                            isJoining = true;
                          });
                          try {
                            final db = FirebaseFirestore.instance;
                            final agencyDoc = await db
                                .collection('agencies')
                                .doc(enteredAgencyId)
                                .get();

                            if (!agencyDoc.exists) {
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                        "Invalid Invite Link or Agency ID!"),
                                    backgroundColor: Colors.redAccent,
                                  ),
                                );
                              }
                              return;
                            }

                            final aData = agencyDoc.data() ?? {};
                            String ownerUid =
                                (aData['ownerUid'] ?? '').toString().trim();
                            final int ownerNumId =
                                (aData['ownerNumericId'] as num?)?.toInt() ??
                                    (int.tryParse(enteredAgencyId) ?? 0);

                            if (ownerUid.isEmpty && ownerNumId > 0) {
                              final uQ = await db
                                  .collection('users')
                                  .where('numericId', isEqualTo: ownerNumId)
                                  .limit(1)
                                  .get();
                              if (uQ.docs.isNotEmpty) {
                                ownerUid = uQ.docs.first.id;
                              }
                            }

                            if (ownerUid == _currentUser!.uid) {
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                        "You cannot join your own agency."),
                                  ),
                                );
                              }
                              return;
                            }

                            if (ownerUid.isEmpty) {
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                        "Agent owner account not linked yet."),
                                    backgroundColor: Colors.redAccent,
                                  ),
                                );
                              }
                              return;
                            }

                            final String agencyName =
                                (aData['name'] ?? 'Agency').toString();

                            final uSnap = await db
                                .collection('users')
                                .doc(_currentUser!.uid)
                                .get();
                            final int resolvedAppNumId = myNumericId != 0
                                ? myNumericId
                                : ((uSnap.data()?['numericId'] as num?)
                                        ?.toInt() ??
                                    0);

                            final reqRef =
                                db.collection('agency_join_requests').doc();

                            await reqRef.set({
                              'requestId': _d(reqRef.id),
                              'agencyId': _d(enteredAgencyId),
                              'agencyName': _d(agencyName),
                              'ownerUid': _d(ownerUid),
                              'ownerNumericId': _d(ownerNumId),
                              'applicantUid': _d(_currentUser!.uid),
                              'applicantNumericId': _d(resolvedAppNumId),
                              'applicantName': _d(fullName),
                              'phone': _d(phone),
                              'country': _d(selectedJoinCountry),
                              'isSubAgentInvite': _d(isSubAgentLink),
                              'status': _d('PENDING'),
                              'createdAt': _d(FieldValue.serverTimestamp()),
                            });

                            await _sendAgencyFormToAgentMessages(
                              targetAgencyId: enteredAgencyId,
                              targetAgencyName: agencyName,
                              ownerUid: ownerUid,
                              formType: 'agency_join_form',
                              requestId: reqRef.id,
                              applicantUid: _currentUser!.uid,
                              applicantNumericId: resolvedAppNumId,
                              applicantName: fullName,
                              phone: phone,
                              country: selectedJoinCountry,
                              isSubAgentInvite: isSubAgentLink,
                            );

                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                      "Form sent to $agencyName! The Agent will receive Agree / Reject in Messages."),
                                  backgroundColor: kTealGreen,
                                ),
                              );
                            }
                          } catch (e) {
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text("Failed to send: $e")),
                              );
                            }
                          } finally {
                            if (ctx.mounted) {
                              setDialogState(() {
                                isJoining = false;
                              });
                            }
                          }
                        },
                  child: isJoining
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          "Send Form",
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }

void _openCreateAgencyForm({
    required int myNumericId,
    required String joinedAgencyId,
    required String joinedAgencyName,
  }) {
    final bool isUnderParentAgent = joinedAgencyId.isNotEmpty;
    _agencyNameController.clear();
    _agencyPhoneController.clear();
    _selectedCountry = "Ethiopia 🇪🇹";

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.black12,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: kOrangeCardStart.withOpacity(0.15),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.business_center_rounded,
                              color: kOrangeCardEnd),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isUnderParentAgent
                                ? "Sub-Agency Application"
                                : "Create An Agency",
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: kTextDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: kOverviewTileBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        isUnderParentAgent
                            ? "You are registered under \"$joinedAgencyName\" (ID: $joinedAgencyId). Your request will be sent to your agent for Agree / Reject approval."
                            : "Your Agency ID will match your Personal ID ($myNumericId). After submitting, Admin approval from the Dashboard will activate your Agency Center.",
                        style: const TextStyle(
                            fontSize: 12, color: kTextDark, height: 1.35),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      "Agency Name *",
                      style: TextStyle(
                        fontSize: 13,

fontWeight: FontWeight.bold,
                        color: kTextDark,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _agencyNameController,
                      decoration: InputDecoration(
                        hintText: "Enter full agency name (e.g. NILE FAMS)",
                        filled: true,
                        fillColor: kBgColor,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      "Phone Number (WhatsApp / Telegram) *",
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: kTextDark,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _agencyPhoneController,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                        hintText: "e.g. +251911223344",
                        filled: true,
                        fillColor: kBgColor,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      "Country *",
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: kTextDark,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: kBgColor,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: _selectedCountry,
                          isExpanded: true,
                          items: _countries.map((c) {
                            return DropdownMenuItem<String>(
                              value: c,
                              child: Text(
                                c,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: kTextDark,
                                ),
                              ),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setSheetState(() {
                                _selectedCountry = val;
                              });
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kTealGreen,

foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: _isCreatingAgency
                            ? null
                            : () async {
                                final name = _agencyNameController.text.trim();
                                final phone =
                                    _agencyPhoneController.text.trim();

                                if (name.isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                        content:
                                            Text("Please enter Agency Name")),
                                  );
                                  return;
                                }
                                if (phone.isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                        content:
                                            Text("Please enter Phone Number")),
                                  );
                                  return;
                                }
                                if (_currentUser == null) return;

                                setSheetState(() {
                                  _isCreatingAgency = true;
                                });
                                setState(() {
                                  _isCreatingAgency = true;
                                });

                                try {
                                  int resolvedNumId = myNumericId;
                                  String applicantName = "User";
                                  final uDoc = await FirebaseFirestore.instance
                                      .collection('users')
                                      .doc(_currentUser!.uid)
                                      .get();
                                  if (uDoc.exists) {
                                    final uData = uDoc.data() ?? {};
                                    if (resolvedNumId == 0) {
                                      resolvedNumId =
                                          (uData['numericId'] as num?)
                                                  ?.toInt() ??
                                              0;
                                    }
                                    applicantName = (uData['name'] ??
                                            uData['nickname'] ??
                                            'User')
                                        .toString();
                                  }

                                  final String newAgencyId = resolvedNumId != 0
                                      ? resolvedNumId.toString()
                                      : _currentUser!.uid
                                          .substring(0, 6)
                                          .toUpperCase();

                                  final String initialStatus =
                                      isUnderParentAgent
                                          ? 'PENDING_PARENT'
                                          : 'PENDING';

                                  final batch =
                                      FirebaseFirestore.instance.batch();

                                  final agencyRef = FirebaseFirestore.instance
                                      .collection('agencies')
                                      .doc(newAgencyId);

batch.set(
                                    agencyRef,
                                    {
                                      'agencyId': _d(newAgencyId),
                                      'ownerUid': _d(_currentUser!.uid),
                                      'ownerNumericId': _d(resolvedNumId),
                                      'ownerName': _d(applicantName),
                                      'parentAgencyId': _d(joinedAgencyId),
                                      'parentAgencyName': _d(joinedAgencyName),
                                      'name': _d(name),
                                      'phone': _d(phone),
                                      'country': _d(_selectedCountry),
                                      'status': _d(initialStatus),
                                      'approvalType': _d(isUnderParentAgent
                                          ? 'PARENT_AGENT'
                                          : 'SUPER_ADMIN'),
                                      'commissionRate': _d(0.04),
                                      'totalHosts': _d(0),
                                      'tags': _d(['VIP Voice']),
                                      'withdrawnCommissionPoints': _d(0),
                                      'bonusCommissionPoints': _d(0),
                                      'createdAt':
                                          _d(FieldValue.serverTimestamp()),
                                    },
                                    SetOptions(merge: true),
                                  );

                                  if (!isUnderParentAgent) {
                                    final reqRef = FirebaseFirestore.instance
                                        .collection('agency_requests')
                                        .doc(newAgencyId);
                                    batch.set(
                                      reqRef,
                                      {
                                        'requestId': _d(newAgencyId),
                                        'agencyId': _d(newAgencyId),
                                        'ownerUid': _d(_currentUser!.uid),
                                        'ownerNumericId': _d(resolvedNumId),
                                        'ownerName': _d(applicantName),
                                        'agencyName': _d(name),
                                        'phone': _d(phone),
                                        'country': _d(_selectedCountry),
                                        'status': _d('PENDING'),
                                        'createdAt':
                                            _d(FieldValue.serverTimestamp()),
                                      },
                                      SetOptions(merge: true),
                                    );
                                  }

                                  await batch.commit();

                                  if (isUnderParentAgent) {
                                    final parentDoc = await FirebaseFirestore
                                        .instance
                                        .collection('agencies')
                                        .doc(joinedAgencyId)
                                        .get();
                                    final pData = parentDoc.data() ?? {};
                                    String parentOwnerUid =
                                        (pData['ownerUid'] ?? '')
                                            .toString()
                                            .trim();
                                    if (parentOwnerUid.isEmpty) {
                                      final int pNum =
                                          (pData['ownerNumericId'] as num?)
                                                  ?.toInt() ??
                                              (int.tryParse(joinedAgencyId) ??
                                                  0);
                                      if (pNum > 0) {
                                        final pq = await FirebaseFirestore
                                            .instance
                                            .collection('users')
                                            .where('numericId',
                                                isEqualTo: pNum)
                                            .limit(1)
                                            .get();
                                        if (pq.docs.isNotEmpty) {
                                          parentOwnerUid = pq.docs.first.id;
                                        }
                                      }
                                    }
                                    if (parentOwnerUid.isNotEmpty) {
                                      await _sendAgencyFormToAgentMessages(
                                        targetAgencyId: joinedAgencyId,
                                        targetAgencyName: joinedAgencyName,
                                        ownerUid: parentOwnerUid,
                                        formType: 'sub_agency_form',
                                        requestId: newAgencyId,
                                        applicantUid: _currentUser!.uid,
                                        applicantNumericId: resolvedNumId,
                                        applicantName: applicantName,
                                        phone: phone,
                                        country: _selectedCountry,
                                        subAgencyId: newAgencyId,
                                        subAgencyName: name,
                                      );
                                    }
                                  }

                                  if (ctx.mounted) Navigator.pop(ctx);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          isUnderParentAgent
                                              ? "Request sent to $joinedAgencyName! Waiting for Agree / Reject."
                                              : "Application submitted! Waiting for Admin Dashboard approval.",
                                        ),
                                        backgroundColor: kTealGreen,
                                      ),
                                    );
                                  }

} catch (e) {
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                          content: Text(
                                              "Failed to submit application: $e")),
                                    );
                                  }
                                } finally {
                                  if (ctx.mounted) {
                                    setSheetState(() {
                                      _isCreatingAgency = false;
                                    });
                                  }
                                  if (mounted) {
                                    setState(() {
                                      _isCreatingAgency = false;
                                    });
                                  }
                                }
                              },
                        child: _isCreatingAgency
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                isUnderParentAgent
                                    ? "Send Request to My Agent"
                                    : "Submit Agency Application",
                                style: const TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.bold),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _respondToSubAgencyRequest({
    required String subAgencyId,
    required String subOwnerUid,
    required String subAgencyName,
    required bool agree,
  }) async {
    try {
      final batch = FirebaseFirestore.instance.batch();
      final subAgencyRef =
          FirebaseFirestore.instance.collection('agencies').doc(subAgencyId);
      final subUserRef =
          FirebaseFirestore.instance.collection('users').doc(subOwnerUid);

      if (agree) {
        batch.update(subAgencyRef, {
          'status': _d('APPROVED'),
          'approvedAt': _d(FieldValue.serverTimestamp()),
        });
        batch.set(
          subUserRef,
          {
            'isAgent': _d(true),
            'role': _d('agent'),
            'allowCreateAgency': _d(true),
          },
          SetOptions(merge: true),
        );
      } else {
        batch.update(subAgencyRef, {
          'status': _d('REJECTED'),
          'rejectedAt': _d(FieldValue.serverTimestamp()),
        });
        batch.set(
          subUserRef,
          {
            'allowCreateAgency': _d(false),
          },
          SetOptions(merge: true),
        );
      }

      await batch.commit();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              agree
                  ? "Agreed! $subAgencyName is now an active Sub-Agency."
                  : "Rejected sub-agency request from $subAgencyName.",
            ),
            backgroundColor: agree ? kTealGreen : kCoralRed,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Error updating request: $e")),
        );
      }
    }
  }

  Future<Map<String, dynamic>> _checkAndSendHostInvite({
    required String agencyId,
    required String agencyName,
  }) async {
    final String rawDigits =
        RegExp(r'\d+').firstMatch(_hostIdController.text.trim())?.group(0) ?? '';
    final int? enteredId = int.tryParse(rawDigits);
    if (enteredId == null || enteredId <= 0) {
      return {
        'ok': false,
        'message': 'Please enter or paste a valid Numeric User ID.',
      };
    }
    if (_currentUser == null) {
      return {'ok': false, 'message': 'Please login first.'};
    }

    final db = FirebaseFirestore.instance;
    final userQuery = await db
        .collection('users')
        .where('numericId', isEqualTo: enteredId)
        .limit(1)
        .get();

    if (userQuery.docs.isEmpty) {
      return {
        'ok': false,
        'message': 'User not found with ID $enteredId.',
      };
    }

    final targetDoc = userQuery.docs.first;
    if (targetDoc.id == _currentUser!.uid) {
      return {
        'ok': false,
        'message': 'You cannot recruit yourself.',
      };
    }

    final targetData = targetDoc.data();
    final String targetName =
        (targetData['name'] ?? targetData['nickname'] ?? 'User').toString();
    final String targetAvatar =
        (targetData['avatarUrl'] ?? targetData['photoURL'] ?? '').toString();
    final String existingAgency = (targetData['agencyId'] ?? '').toString().trim();
    final String ownedAgency = (targetData['ownedAgencyId'] ?? '').toString().trim();
    final bool isAlreadyAgent = targetData['isAgent'] == true ||
        (targetData['role'] ?? '').toString() == 'agent';

    if (existingAgency.isNotEmpty || ownedAgency.isNotEmpty || isAlreadyAgent) {
      return {
        'ok': false,
        'alreadyHasAgency': true,
        'message':
            '⚠️ $targetName (ID: $enteredId) already has an agency! (ኤጀንት/ኤጀንሲ አለው)',
      };
    }

    final myDoc = await db.collection('users').doc(_currentUser!.uid).get();
    final myData = myDoc.data() ?? {};
    final String agentOwnerName =
        (myData['name'] ?? myData['nickname'] ?? agencyName).toString();
    final String agentOwnerAvatar =
        (myData['avatarUrl'] ?? myData['photoURL'] ?? '').toString();
    final int agentOwnerNumId =
        (myData['numericId'] as num?)?.toInt() ?? (int.tryParse(agencyId) ?? 0);

    final reqRef = db.collection('agency_join_requests').doc();
    await reqRef.set({
      'requestId': _d(reqRef.id),
      'agencyId': _d(agencyId),
      'agencyName': _d(agencyName),
      'ownerUid': _d(_currentUser!.uid),
      'ownerNumericId': _d(agentOwnerNumId),
      'applicantUid': _d(targetDoc.id),
      'applicantNumericId': _d(enteredId),
      'applicantName': _d(targetName),
      'direction': _d('AGENT_TO_USER'),
      'status': _d('PENDING'),
      'createdAt': _d(FieldValue.serverTimestamp()),
    });

    final ids = [_currentUser!.uid, targetDoc.id]..sort();
    final String chatId = "${ids[0]}_${ids[1]}";
    final String inviteText =
        "🎉 Agency Invitation: $agencyName (ID: $agencyId) invited you to join as a Host! Tap Agree or Reject.";

    final chatRef = db.collection('direct_chats').doc(chatId);
    await chatRef.collection('messages').add({
      'senderUid': _currentUser!.uid,
      'type': 'agency_host_invite',
      'requestId': reqRef.id,
      'agencyId': agencyId,
      'agencyName': agencyName,
      'ownerUid': _currentUser!.uid,
      'ownerName': agentOwnerName,
      'applicantUid': targetDoc.id,
      'applicantNumericId': enteredId.toString(),
      'applicantName': targetName,
      'formStatus': 'PENDING',
      'text': inviteText,
      'timestamp': FieldValue.serverTimestamp(),
    });

    await chatRef.set({
      'participants': [_currentUser!.uid, targetDoc.id],
      'participantNames': {
        _currentUser!.uid: agentOwnerName,
        targetDoc.id: targetName,
      },
      'participantAvatars': {
        _currentUser!.uid: agentOwnerAvatar,
        targetDoc.id: targetAvatar,
      },
      'lastMessage': inviteText,
      'updatedAt': FieldValue.serverTimestamp(),
      'unreadCounts': {
        targetDoc.id: FieldValue.increment(1),
        _currentUser!.uid: 0,
      },
    }, SetOptions(merge: true));

    await db
        .collection('users')
        .doc(targetDoc.id)
        .collection('system_messages')
        .add({
      'title': 'New Agency Invitation ($agencyName)',
      'subtitle': inviteText,
      'body': inviteText,
      'unread': true,
      'timestamp': FieldValue.serverTimestamp(),
    });

    _hostIdController.clear();
    return {
      'ok': true,
      'message':
          '✅ Success! Invitation sent to $targetName (ID: $enteredId). Waiting for them to tap Agree / Reject in Messages.',
    };
  }

  Future<void> _toggleHostCreateAgencyPermission(
      String hostUid, String hostName, bool allow) async {
    try {
      await FirebaseFirestore.instance.collection('users').doc(hostUid).update({
        'allowCreateAgency': _d(allow),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              allow
                  ? "Granted agency creation permission to $hostName"
                  : "Revoked agency creation permission from $hostName",
            ),
            backgroundColor: allow ? kTealGreen : kTextDark,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Error updating permission: $e")),
        );
      }
    }
  }

Future<void> _removeHostFromAgency(
      String agencyId, String hostUid, String hostName) async {
    try {
      final batch = FirebaseFirestore.instance.batch();
      final userRef =
          FirebaseFirestore.instance.collection('users').doc(hostUid);
      final hostRef =
          FirebaseFirestore.instance.collection('hosts').doc(hostUid);
      final agencyRef =
          FirebaseFirestore.instance.collection('agencies').doc(agencyId);

      batch.update(userRef, {
        'agencyId': _d(''),
        'agencyName': _d(''),
        'isHost': _d(false),
        'allowCreateAgency': _d(false),
      });

      batch.set(
        hostRef,
        {
          'agencyId': _d(''),
          'agencyName': _d(''),
          'status': _d('removed'),
          'updatedAt': _d(FieldValue.serverTimestamp()),
        },
        SetOptions(merge: true),
      );

      batch.update(agencyRef, {
        'totalHosts': _d(FieldValue.increment(-1)),
      });

      await batch.commit();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("$hostName removed from agency")),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Error removing host: $e")),
        );
      }
    }
  }

  void _showInviteHostSheet(String agencyId, String agencyName) {
    final String hostLink = _buildHostInviteLink(agencyId);
    String? checkStatusText;
    bool checkStatusOk = false;
    bool checking = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: kTealGreen.withOpacity(0.12),
                          shape: BoxShape.circle,
                        ),
                        child:
                            const Icon(Icons.person_add_alt_1, color: kTealGreen),
                      ),
                      const SizedBox(width: 10),
                      const Text(
                        "Recruit / Invite Host",
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: kTextDark,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    "Paste User Numeric ID & Check Availability:",
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: kTextDark,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _hostIdController,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            hintText: "e.g. 100086",
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            suffixIcon: TextButton(
                              onPressed: () async {
                                final clip =
                                    await Clipboard.getData('text/plain');
                                final txt = (clip?.text ?? '').trim();
                                final digits = RegExp(r'\d+')
                                        .firstMatch(txt)
                                        ?.group(0) ??
                                    txt;
                                if (digits.isNotEmpty) {
                                  setSheetState(() {
                                    _hostIdController.text = digits;
                                    checkStatusText = null;
                                  });
                                }
                              },
                              child: const Text(
                                "Paste",
                                style: TextStyle(
                                  color: kCyanBlue,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kTealGreen,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 14,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: checking
                            ? null
                            : () async {
                                setSheetState(() {
                                  checking = true;
                                  checkStatusText = null;
                                });
                                try {
                                  final res = await _checkAndSendHostInvite(
                                    agencyId: agencyId,
                                    agencyName: agencyName,
                                  );
                                  if (ctx.mounted) {
                                    setSheetState(() {
                                      checkStatusOk = res['ok'] == true;
                                      checkStatusText =
                                          (res['message'] ?? '').toString();
                                    });
                                  }
                                } catch (e) {
                                  if (ctx.mounted) {
                                    setSheetState(() {
                                      checkStatusOk = false;
                                      checkStatusText = "Error: $e";
                                    });
                                  }
                                } finally {
                                  if (ctx.mounted) {
                                    setSheetState(() => checking = false);
                                  }
                                }
                              },
                        child: checking
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text(
                                "Check",
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                      ),
                    ],
                  ),
                  if (checkStatusText != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: checkStatusOk
                            ? const Color(0xFFE8F5E9)
                            : const Color(0xFFFEE2E2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: checkStatusOk ? kTealGreen : kCoralRed,
                          width: 1.2,
                        ),
                      ),
                      child: Text(
                        checkStatusText!,
                        style: TextStyle(
                          color: checkStatusOk
                              ? const Color(0xFF107C41)
                              : const Color(0xFFB91C1C),
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: kOverviewTileBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: kTealGreen.withOpacity(0.35)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "Or Share Host Invite Link:",
                          style: TextStyle(
                              fontSize: 12,
                              color: kTextMuted,
                              fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          hostLink,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: kTealGreen,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: kTealGreen,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                ),
                                onPressed: () {
                                  _copyText(hostLink, "Host Invite Link");
                                },
                                icon: const Icon(Icons.link_rounded, size: 16),
                                label: const Text("Copy Link",
                                    style:
                                        TextStyle(fontWeight: FontWeight.bold)),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: kTextDark,
                                side: const BorderSide(color: kTealGreen),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                ),
                              ),
                              onPressed: () {
                                _copyText(agencyId, "Agency ID");
                              },
                              icon: const Icon(Icons.copy, size: 15),
                              label: Text("ID: $agencyId"),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showInviteAgencySheet(String parentAgencyId) {
    final subOwnerCtrl = TextEditingController();
    bool permitting = false;
    final String agentLink = _buildAgentInviteLink(parentAgencyId);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: kCyanBlue.withOpacity(0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.group_add, color: kCyanBlue),
                      ),
                      const SizedBox(width: 10),
                      const Text(
                        "Invite Agent / Sub-Agency",
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: kTextDark,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE0F2FE),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: kCyanBlue.withOpacity(0.4)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "Agent Invite Link (Send to Recruit Sub-Agents):",
                          style: TextStyle(
                              fontSize: 12,
                              color: kTextDark,
                              fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          agentLink,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0284C7),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: kCyanBlue,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),

),
                            ),
                            onPressed: () {
                              _copyText(agentLink, "Agent Invite Link");
                            },
                            icon: const Icon(Icons.link_rounded, size: 16),
                            label: const Text("Copy Agent Invite Link",
                                style: TextStyle(fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    "Or Grant Sub-Agency Permission by Host Numeric ID:",
                    style: TextStyle(fontSize: 12.5, color: kTextMuted),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: subOwnerCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: "Host Numeric ID",
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kTextDark,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: permitting
                          ? null
                          : () async {
                              final targetId =
                                  int.tryParse(subOwnerCtrl.text.trim());
                              if (targetId == null) return;
                              setModalState(() {
                                permitting = true;
                              });

                              try {
                                final q = await FirebaseFirestore.instance
                                    .collection('users')
                                    .where('numericId', isEqualTo: targetId)
                                    .limit(1)
                                    .get();
                                if (q.docs.isEmpty) {
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text("User ID not found!"),
                                      ),
                                    );
                                  }
                                } else {
                                  await q.docs.first.reference.set({
                                    'agencyId': _d(parentAgencyId),
                                    'allowCreateAgency': _d(true),
                                  }, SetOptions(merge: true));
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          "Permission granted to ID $targetId to create a sub-agency!",
                                        ),

backgroundColor: kCyanBlue,
                                      ),
                                    );
                                  }
                                }
                              } finally {
                                if (ctx.mounted) {
                                  setModalState(() {
                                    permitting = false;
                                  });
                                }
                              }
                            },
                      child: const Text(
                        "Grant Sub-Agency Permission",
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showEditNameDialog(String agencyId, String currentName) {
    final ctrl = TextEditingController(text: currentName);
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text(
            "Edit Agency Name",
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          content: TextField(
            controller: ctrl,
            decoration: InputDecoration(
              hintText: "Enter agency name",
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
              },
              child: const Text("Cancel"),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: kTealGreen,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final val = ctrl.text.trim();
                if (val.isNotEmpty) {
                  await FirebaseFirestore.instance
                      .collection('agencies')
                      .doc(agencyId)
                      .update({'name': _d(val)});
                }
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text("Save"),
            ),
          ],
        );
      },
    );
  }

  void _showAgencyTagSheet(String agencyId, List<dynamic> currentTags) {
    final allTags = [
      "VIP Voice",
      "PK Champions",
      "Music & Party",
      "24/7 Active",
      "Top Recruiters",
    ];
    final Set<String> selected = {};
    for (final item in currentTags) {
      selected.add(item.toString());
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Agency Tag",
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: kTextDark,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    "Choose up to 2 tags for your agency badge:",
                    style: TextStyle(fontSize: 12.5, color: kTextMuted),

),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: allTags.map((tag) {
                      final isOn = selected.contains(tag);
                      return FilterChip(
                        label: Text(tag),
                        selected: isOn,
                        selectedColor: kTealGreen.withOpacity(0.2),
                        checkmarkColor: kTealGreen,
                        onSelected: (val) {
                          setModalState(() {
                            if (val && _lt(selected.length, 2)) {
                              selected.add(tag);
                            } else {
                              selected.remove(tag);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kTealGreen,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () async {
                        await FirebaseFirestore.instance
                            .collection('agencies')
                            .doc(agencyId)
                            .update({'tags': _d(selected.toList())});
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      child: const Text(
                        "Save Tag",
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showRulesSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "Commission Rules",
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: kTextDark,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                "10,000 Points = \$1.00 USD • Minimum Payout: \$10.00 USD",
                style: TextStyle(fontSize: 12.5, color: kTextMuted),
              ),
              const SizedBox(height: 12),
              ..._tiers.map((t) {
                final minStr =
                    _fmtNum((t['min'] as num).toInt(), decimals: 0);
                final maxStr =
                    _fmtNum((t['max'] as num).toInt(), decimals: 0);
                final pct = (((t['rate'] as num).toDouble()) * 100).round();
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: kOverviewTileBg,

borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        "$minStr – $maxStr pts",
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: kTextDark,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: kTealGreen,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          "$pct%",
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        );
      },
    );
  }

  void _showSupportSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "Customer Support",
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: kTextDark,
                ),
              ),
              const SizedBox(height: 14),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF25D366),
                  child: Icon(Icons.chat_rounded, color: Colors.white),
                ),
                title: const Text(
                  "WhatsApp Support",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(kAdminWhatsapp),
                trailing: TextButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _copyText(kAdminWhatsapp, "WhatsApp");
                  },
                  child: const Text(
                    "Copy",
                    style: TextStyle(
                      color: kTealGreen,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF2AABEE),
                  child: Icon(Icons.send_rounded, color: Colors.white),
                ),
                title: const Text(
                  "Telegram Support",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(kAdminTelegram),
                trailing: TextButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _copyText(kAdminTelegram, "Telegram");
                  },
                  child: const Text(
                    "Copy",
                    style: TextStyle(
                      color: kCyanBlue,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

void _showHostsSheet(
      String agencyId, String agencyName, List<QueryDocumentSnapshot> hosts) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.65,
          maxChildSize: 0.9,
          builder: (_, scrollCtrl) {
            return Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        "Host Number (${hosts.length})",
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: kTextDark,
                        ),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kTealGreen,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _showInviteHostSheet(agencyId, agencyName);
                        },
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text("Invite Host"),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    "Toggle 'Allow Agency' to permit a host to create their own sub-agency.",
                    style: TextStyle(fontSize: 12, color: kTextMuted),
                  ),
                  const SizedBox(height: 12),
                  if (hosts.isEmpty)
                    const Expanded(
                      child: Center(
                        child: Text(
                          "No hosts recruited yet.",
                          style: TextStyle(color: kTextMuted),
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: ListView.separated(
                        controller: scrollCtrl,
                        itemCount: hosts.length,
                        separatorBuilder: (_, __) {
                          return const Divider(height: 1);
                        },
                        itemBuilder: (_, idx) {
                          final doc = hosts[idx];
                          final raw = doc.data();
                          final Map<String, dynamic> h =
                              raw is Map<String, dynamic> ? raw : {};
                          final name = (h['name'] ?? 'Host').toString();
                          final numericId =
                              (h['numericId'] as num?)?.toInt() ?? 0;
                          int pts = (h['points'] as num?)?.toInt() ?? 0;
                          if (pts == 0) {
                            pts = (h['diamonds'] as num?)?.toInt() ?? 0;
                          }
                          final bool canCreate = h['allowCreateAgency'] == true;
                          final String hAvatar =
                              (h['avatarUrl'] ?? h['photoURL'] ?? '')
                                  .toString();
                          final ImageProvider? hImg =
                              _resolveAvatarProvider(hAvatar);

return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor: kTealGreen.withOpacity(0.15),
                                  backgroundImage: hImg,
                                  child: hImg == null
                                      ? Text(
                                          name.isNotEmpty
                                              ? name[0].toUpperCase()
                                              : "H",
                                          style: const TextStyle(
                                            color: kTealGreen,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        )
                                      : null,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                      ),
                                      Text(
                                        "ID: $numericId • $pts pts",
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: kTextMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Column(
                                  children: [
                                    const Text(
                                      "Allow Agency",
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: kTextMuted,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    SizedBox(
                                      height: 28,
                                      child: Switch(
                                        value: canCreate,
                                        activeColor: kTealGreen,
                                        onChanged: (val) {
                                          Navigator.pop(ctx);
                                          _toggleHostCreateAgencyPermission(
                                            doc.id,
                                            name,
                                            val,
                                          );
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.remove_circle_outline,
                                    color: Colors.redAccent,

size: 20,
                                  ),
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    _removeHostFromAgency(
                                        agencyId, doc.id, name);
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showSubAgenciesSheet(
    String parentAgencyId,
    List<QueryDocumentSnapshot> approvedSubAgencies,
    List<QueryDocumentSnapshot> pendingSubRequests,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    "Sub-agency Number (${approvedSubAgencies.length})",
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: kTextDark,
                    ),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kCyanBlue,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _showInviteAgencySheet(parentAgencyId);
                    },
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text("Invite Agency"),
                  ),
                ],
              ),
              if (pendingSubRequests.isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text(
                  "Pending Sub-Agency Requests:",
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: kCoralRed,
                  ),
                ),
                const SizedBox(height: 8),
                ...pendingSubRequests.map((doc) {
                  final Map<String, dynamic> req =
                      doc.data() is Map<String, dynamic>
                          ? doc.data() as Map<String, dynamic>
                          : {};
                  final String subName =
                      (req['name'] ?? 'Sub-Agency').toString();
                  final String subOwnerUid =
                      (req['ownerUid'] ?? '').toString();
                  final String phone = (req['phone'] ?? '').toString();
                  final String country = (req['country'] ?? '').toString();

                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF7ED),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: kOrangeCardStart),

),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "$subName (ID: ${doc.id})",
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: kTextDark,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          "Phone: $phone • $country",
                          style: const TextStyle(
                            fontSize: 12,
                            color: kTextMuted,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: kTealGreen,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _respondToSubAgencyRequest(
                                    subAgencyId: doc.id,
                                    subOwnerUid: subOwnerUid,
                                    subAgencyName: subName,
                                    agree: true,
                                  );
                                },
                                child: const Text("Agree",
                                    style:
                                        TextStyle(fontWeight: FontWeight.bold)),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: kCoralRed,
                                  side: const BorderSide(color: kCoralRed),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _respondToSubAgencyRequest(
                                    subAgencyId: doc.id,
                                    subOwnerUid: subOwnerUid,
                                    subAgencyName: subName,
                                    agree: false,
                                  );
                                },
                                child: const Text("Reject",
                                    style:
                                        TextStyle(fontWeight: FontWeight.bold)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
              ],
              const SizedBox(height: 12),
              if (approvedSubAgencies.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(

child: Text(
                      "No active sub-agencies yet.",
                      style: TextStyle(color: kTextMuted),
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: approvedSubAgencies.length,
                    separatorBuilder: (_, __) {
                      return const Divider(height: 1);
                    },
                    itemBuilder: (_, idx) {
                      final doc = approvedSubAgencies[idx];
                      final raw = doc.data();
                      final Map<String, dynamic> s =
                          raw is Map<String, dynamic> ? raw : {};
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor: kCyanBlue.withOpacity(0.15),
                          child: const Icon(Icons.apartment, color: kCyanBlue),
                        ),
                        title: Text(
                          (s['name'] ?? 'Sub-Agency').toString(),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                            "ID: ${s['agencyId'] ?? doc.id} • ${s['country'] ?? ''}"),
                        trailing: Text(
                          "${s['totalHosts'] ?? 0} Hosts",
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: kCyanBlue,
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

void _showIncomeAndPayoutSheet({
    required String title,
    required String agencyId,
    required String agencyName,
    required int availableCommissionPoints,
    required double commissionUsd,
    required int ratePct,
    List<QueryDocumentSnapshot> breakdownDocs = const [],
    bool isSubAgencyBreakdown = false,
  }) {
    final bool canWithdraw = _gte(commissionUsd, 10.0);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            String accountHint = "Enter Binance Pay ID";
            if (_selectedPayoutMethod == "Telebirr") {
              accountHint = "Enter Telebirr Phone (+251...)";
            } else if (_selectedPayoutMethod == "CBE Bank") {
              accountHint = "Enter CBE Account (1000...)";
            }

            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: kTextDark,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [kMintCardStart, kMintCardEnd],
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Available Net Commission ($ratePct% Rate)",
                            style: const TextStyle(
                                fontSize: 12, color: kTextMuted),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            "\$${commissionUsd.toStringAsFixed(2)} USD",
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                              color: kTextDark,
                            ),
                          ),
                          Text(
                            "$availableCommissionPoints Points (10,000 Pts = \$1)",
                            style: const TextStyle(
                                fontSize: 11.5, color: kTextMuted),
                          ),
                        ],
                      ),
                    ),
                    if (breakdownDocs.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        isSubAgencyBreakdown
                            ? "Sub-Agency Breakdown:"
                            : "Host Income Breakdown:",
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,

color: kTextDark,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        constraints: const BoxConstraints(maxHeight: 150),
                        decoration: BoxDecoration(
                          color: kBgColor,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: breakdownDocs.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final raw = breakdownDocs[i].data();
                            final Map<String, dynamic> item =
                                raw is Map<String, dynamic> ? raw : {};
                            final String itemName =
                                (item['name'] ?? 'Member').toString();
                            int pts = (item['points'] as num?)?.toInt() ?? 0;
                            if (pts == 0) {
                              pts = (item['diamonds'] as num?)?.toInt() ?? 0;
                            }
                            if (pts == 0) {
                              pts =
                                  (item['totalHostPoints'] as num?)?.toInt() ??
                                      0;
                            }
                            final int commEarned =
                                ((pts * ratePct) / 100).round();
                            return ListTile(
                              dense: true,
                              title: Text(
                                itemName,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                              subtitle: Text(
                                "Points: ${_fmtNum(pts, decimals: 0)}",
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: Text(
                                "+${_fmtNum(commEarned, decimals: 0)} Comm",
                                style: const TextStyle(
                                  color: kTealGreen,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    const Text(
                      "Withdraw Method:",
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: kTextDark,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        "Binance Pay (USDT)",
                        "Telebirr",
                        "CBE Bank",
                      ].map((method) {
                        final isSel = _selectedPayoutMethod == method;
                        return ChoiceChip(
                          label: Text(method),
                          selected: isSel,
                          selectedColor: kTealGreen,
                          labelStyle: TextStyle(
                            color: isSel ? Colors.white : kTextDark,
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,

),
                          onSelected: (_) {
                            setSheetState(() {
                              _selectedPayoutMethod = method;
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _payoutAccountController,
                      decoration: InputDecoration(
                        hintText: accountHint,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor:
                              canWithdraw ? kTealGreen : Colors.black26,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(23),
                          ),
                        ),
                        onPressed: canWithdraw
                            ? () async {
                                final accountVal =
                                    _payoutAccountController.text.trim();
                                if (accountVal.isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content:
                                          Text("Please enter account details"),
                                    ),
                                  );
                                  return;
                                }

                                Navigator.pop(ctx);

                                final String currencyCode =
                                    _selectedPayoutMethod ==
                                            "Binance Pay (USDT)"
                                        ? "USDT"
                                        : "ETB";

                                final batch =
                                    FirebaseFirestore.instance.batch();
                                final requestRef = FirebaseFirestore.instance
                                    .collection('withdraw_requests')
                                    .doc();

                                batch.set(requestRef, {
                                  'requestId': _d(requestRef.id),
                                  'userUid': _d(_currentUser!.uid),
                                  'uid': _d(_currentUser!.uid),
                                  'userNumericId': _d(widget.userNumericId),
                                  'userName': _d("$agencyName (Agency)"),
                                  'agencyId': _d(agencyId),
                                  'points': _d(availableCommissionPoints),
                                  'usdAmount': _d(commissionUsd),
                                  'method': _d(_selectedPayoutMethod),
                                  'currency': _d(currencyCode),
                                  'account': _d(accountVal),
                                  'accountDetails': _d(accountVal),
                                  'type': _d('AGENCY_COMMISSION'),
                                  'status': _d('PENDING'),
                                  'createdAt': _d(FieldValue.serverTimestamp()),
                                });

final agencyRef = FirebaseFirestore.instance
                                    .collection('agencies')
                                    .doc(agencyId);
                                batch.update(agencyRef, {
                                  'withdrawnCommissionPoints': _d(
                                      FieldValue.increment(
                                          availableCommissionPoints)),
                                });

                                await batch.commit();
                                _payoutAccountController.clear();

                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        "Agency payout request submitted for review!",
                                      ),
                                      backgroundColor: kTealGreen,
                                    ),
                                  );
                                }
                              }
                            : null,
                        child: Text(
                          canWithdraw
                              ? "Withdraw Agency Profit"
                              : "Min. \$10.00 USD to Withdraw",
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = _currentUser;
    if (user == null) {
      return const Scaffold(
        backgroundColor: kBgColor,
        body: Center(
          child: Text("Please login first", style: TextStyle(color: kTextDark)),
        ),
      );
    }

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .snapshots(),
      builder: (context, userSnap) {
        if (userSnap.hasError) {
          return const Scaffold(
            backgroundColor: kBgColor,
            body: Center(
              child: Text("Failed to load user profile"),
            ),
          );
        }
        final docSnap = userSnap.data;
        final rawUser = docSnap?.data();
        final Map<String, dynamic> userData =
            rawUser is Map<String, dynamic> ? rawUser : {};
        final String joinedAgencyId =
            (userData['agencyId'] ?? '').toString().trim();
        final String joinedAgencyName =
            (userData['agencyName'] ?? '').toString().trim();
        final String userAvatarUrl =
            (userData['avatarUrl'] ?? userData['photoURL'] ?? '')
                .toString()
                .trim();
        final int dbNumId = (userData['numericId'] as num?)?.toInt() ?? 0;
        final int myNumericId =
            widget.userNumericId != 0 ? widget.userNumericId : dbNumId;
        final int rawVipLvl = (userData['vipLevel'] as num?)?.toInt() ?? 0;
        final int rawFrameLvl =
            (userData['activeVipFrameLevel'] as num?)?.toInt() ?? rawVipLvl;
        final Timestamp? vipExpTs = userData['vipExpiresAt'] as Timestamp?;
        bool vipIsActive = false;
        if (rawVipLvl > 0) {
          if (vipExpTs == null || vipExpTs.toDate().isAfter(DateTime.now())) {
            vipIsActive = true;
          }
        }
        final int activeAgencyVipFrame = vipIsActive ? rawFrameLvl : 0;

        return StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('agencies')
              .where('ownerUid', isEqualTo: user.uid)
              .limit(1)
              .snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Scaffold(
                backgroundColor: kBgColor,
                body: Center(
                  child: Text("Failed to load agency data"),
                ),
              );
            }
            if (!snapshot.hasData) {
              return const Scaffold(
                backgroundColor: kBgColor,
                body: Center(
                  child: CircularProgressIndicator(color: kTealGreen),
                ),
              );
            }

            final qSnap = snapshot.data!;
            if (qSnap.docs.isEmpty) {
              return _buildAgentEntryScreen(
                myNumericId: myNumericId,
                joinedAgencyId: joinedAgencyId,
                joinedAgencyName: joinedAgencyName,
                pendingAgencyData: null,
              );
            }

            final agencyDoc = qSnap.docs.first;
            final rawAgency = agencyDoc.data();
            final Map<String, dynamic> agencyData =
                rawAgency is Map<String, dynamic> ? rawAgency : {};

if (myNumericId != 0) {
              if (agencyDoc.id != myNumericId.toString()) {
                if (!_isMigratingId) {
                  _isMigratingId = true;
                  final String targetId = myNumericId.toString();
                  final Map<String, dynamic> updatedData = {
                    'agencyId': _d(targetId)
                  };
                  agencyData.forEach((k, v) {
                    updatedData[k] = v;
                  });
                  updatedData['agencyId'] = targetId;
                  updatedData['ownerNumericId'] = myNumericId;
                  if (updatedData['status'] == null) {
                    updatedData['status'] = 'APPROVED';
                  }
                  FirebaseFirestore.instance
                      .collection('agencies')
                      .doc(targetId)
                      .set(updatedData, SetOptions(merge: true))
                      .then((_) async {
                    try {
                      await agencyDoc.reference.delete();
                    } catch (_) {}
                    _isMigratingId = false;
                  }).catchError((_) {
                    _isMigratingId = false;
                  });
                }
              }
            }

            final String status =
                (agencyData['status'] ?? 'APPROVED').toString().toUpperCase();

            if (status != 'APPROVED') {
              return _buildAgentEntryScreen(
                myNumericId: myNumericId,
                joinedAgencyId: joinedAgencyId,
                joinedAgencyName: joinedAgencyName,
                pendingAgencyData: agencyData,
              );
            }

            final agencyId = agencyDoc.id;
            final String agencyName =
                (agencyData['name'] ?? "MY AGENCY").toString();
            final int withdrawnPoints =
                (agencyData['withdrawnCommissionPoints'] as num?)?.toInt() ?? 0;
            final int bonusCommissionPoints =
                (agencyData['bonusCommissionPoints'] as num?)?.toInt() ?? 0;
            final List<dynamic> tags = agencyData['tags'] is List
                ? List.of(agencyData['tags'] as List)
                : ["VIP Voice"];

            return StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('users')
                  .where('agencyId', isEqualTo: agencyId)
                  .snapshots(),
              builder: (context, hostsSnap) {
                final List<QueryDocumentSnapshot> hostsList =
                    hostsSnap.hasData ? hostsSnap.data!.docs : [];

                int totalHostPoints = 0;
                int todayHostPoints = 0;

                for (final doc in hostsList) {
                  final rawH = doc.data();
                  final Map<String, dynamic> hData =
                      rawH is Map<String, dynamic> ? rawH : {};
                  int pts = (hData['points'] as num?)?.toInt() ?? 0;
                  final int dia = (hData['diamonds'] as num?)?.toInt() ?? 0;
                  final int recGift =
                      (hData['receivedGiftPoints'] as num?)?.toInt() ?? 0;
                  final int weekPts =
                      (hData['weekTaskPoints'] as num?)?.toInt() ?? 0;
                  if (dia > pts) pts = dia;
                  if (recGift > pts) pts = recGift;
                  if (weekPts > pts) pts = weekPts;

                  int tPts = (hData['todayTaskPoints'] as num?)?.toInt() ?? 0;
                  final int tGiftPts =
                      (hData['todayPoints'] as num?)?.toInt() ?? 0;
                  if (tGiftPts > tPts) tPts = tGiftPts;

                  totalHostPoints += pts;
                  todayHostPoints += tPts;
                }
                final int ownerPts =
                    (userData['receivedGiftPoints'] as num?)?.toInt() ??
                        (userData['points'] as num?)?.toInt() ??
                        0;
                if (hostsList.isEmpty && ownerPts > totalHostPoints) {
                  totalHostPoints = ownerPts;
                }
                final int docTotalPts =
                    (agencyData['totalHostPoints'] as num?)?.toInt() ?? 0;
                final int docTodayPts =
                    (agencyData['todayHostPoints'] as num?)?.toInt() ?? 0;
                if (docTotalPts > totalHostPoints) {
                  totalHostPoints = docTotalPts;
                }
                if (docTodayPts > todayHostPoints) {
                  todayHostPoints = docTodayPts;
                }

                return StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('agencies')
                      .where('parentAgencyId', isEqualTo: agencyId)
                      .snapshots(),
                  builder: (context, subSnap) {
                    final List<QueryDocumentSnapshot> allChildDocs =
                        subSnap.hasData ? subSnap.data!.docs : [];

                    final List<QueryDocumentSnapshot> approvedSubAgencies = [];
                    final List<QueryDocumentSnapshot> pendingSubRequests = [];
                    final List<String> approvedSubIds = [];

for (final sDoc in allChildDocs) {
                      final Map<String, dynamic> sMap =
                          sDoc.data() is Map<String, dynamic>
                              ? sDoc.data() as Map<String, dynamic>
                              : {};
                      final String sStatus =
                          (sMap['status'] ?? 'APPROVED').toString();
                      if (sStatus == 'PENDING_PARENT') {
                        pendingSubRequests.add(sDoc);
                      } else if (sStatus == 'APPROVED') {
                        approvedSubAgencies.add(sDoc);
                        approvedSubIds.add(sDoc.id);
                      }
                    }

                    if (approvedSubIds.isEmpty) {
                      return _buildAgencyDashboardScaffold(
                        agencyId: agencyId,
                        agencyName: agencyName,
                        userAvatarUrl: userAvatarUrl,
                        activeVipFrameLevel: activeAgencyVipFrame,
                        tags: tags,
                        hostsList: hostsList,
                        approvedSubAgencies: approvedSubAgencies,
                        pendingSubRequests: pendingSubRequests,
                        totalHostPoints: totalHostPoints,
                        todayHostPoints: todayHostPoints,
                        totalSubHostPoints: 0,
                        todaySubHostPoints: 0,
                        withdrawnPoints: withdrawnPoints,
                        bonusCommissionPoints: bonusCommissionPoints,
                      );
                    }

                    return StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance
                          .collection('users')
                          .where('agencyId',
                              whereIn: approvedSubIds.take(10).toList())
                          .snapshots(),
                      builder: (context, subHostsSnap) {
                        int totalSubHostPoints = 0;
                        int todaySubHostPoints = 0;

                        if (subHostsSnap.hasData) {
                          for (final shDoc in subHostsSnap.data!.docs) {
                            final rawSh = shDoc.data();
                            final Map<String, dynamic> shData =
                                rawSh is Map<String, dynamic> ? rawSh : {};
                            int sPts = (shData['points'] as num?)?.toInt() ?? 0;
                            final int sDia =
                                (shData['diamonds'] as num?)?.toInt() ?? 0;
                            final int sRec =
                                (shData['receivedGiftPoints'] as num?)?.toInt() ??
                                    0;
                            if (sDia > sPts) sPts = sDia;
                            if (sRec > sPts) sPts = sRec;

                            int stPts =
                                (shData['todayTaskPoints'] as num?)?.toInt() ??
                                    0;
                            final int stGift =
                                (shData['todayPoints'] as num?)?.toInt() ?? 0;
                            if (stGift > stPts) stPts = stGift;

                            totalSubHostPoints += sPts;
                            todaySubHostPoints += stPts;
                          }
                        }

                        return _buildAgencyDashboardScaffold(
                          agencyId: agencyId,
                          agencyName: agencyName,
                          userAvatarUrl: userAvatarUrl,
                          activeVipFrameLevel: activeAgencyVipFrame,
                          tags: tags,
                          hostsList: hostsList,
                          approvedSubAgencies: approvedSubAgencies,
                          pendingSubRequests: pendingSubRequests,
                          totalHostPoints: totalHostPoints,
                          todayHostPoints: todayHostPoints,
                          totalSubHostPoints: totalSubHostPoints,
                          todaySubHostPoints: todaySubHostPoints,
                          withdrawnPoints: withdrawnPoints,
                          bonusCommissionPoints: bonusCommissionPoints,
                        );
                      },
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  String _lastSyncedAgencyGradeKey = "";
  int _lastCreditedGrossComm = -1;
  bool _isSyncingAgencyGrade = false;

  void _persistSyncedAgencyGradeAndCreditPoints({
    required String agencyId,
    required String agencyGrade,
    required int combinedPoints,
    required double currentRate,
    required int grossCommissionPoints,
  }) {
    final uid = _currentUser?.uid ?? "";
    final String syncKey =
        "${agencyId}_${agencyGrade}_${combinedPoints}_$grossCommissionPoints";
    if (_isSyncingAgencyGrade || _lastSyncedAgencyGradeKey == syncKey) return;
    _lastSyncedAgencyGradeKey = syncKey;
    _isSyncingAgencyGrade = true;

    Future.microtask(() async {
      try {
        final db = FirebaseFirestore.instance;
        final agencyRef = db.collection('agencies').doc(agencyId);
        // NOTE: Do NOT write 'totalHostPoints': combinedPoints here, otherwise
        // docTotalPts grows by +totalSubHostPoints on every snapshot (infinite loop).
        await agencyRef.set({
          'agencyGrade': _d(agencyGrade),
          'commissionRate': _d(currentRate),
          'combinedAgencyPoints': _d(combinedPoints),
        }, SetOptions(merge: true));

        if (uid.isNotEmpty && _lastCreditedGrossComm != grossCommissionPoints) {
          _lastCreditedGrossComm = grossCommissionPoints;
          final userRef = db.collection('users').doc(uid);
          await db.runTransaction((tx) async {
            final aSnap = await tx.get(agencyRef);
            final aData = aSnap.data() ?? <String, dynamic>{};
            final int alreadyCredited =
                (aData['creditedToUserPoints'] as num?)?.toInt() ?? 0;
            final int delta = grossCommissionPoints - alreadyCredited;
            if (delta > 0) {
              tx.set(
                agencyRef,
                {
                  'creditedToUserPoints': grossCommissionPoints,
                },
                SetOptions(merge: true),
              );
            }
            tx.set(
              userRef,
              {
                'agencyLevel': _d(agencyGrade),
                'combinedAgencyPoints': _d(combinedPoints),
                if (delta > 0) 'points': _d(FieldValue.increment(delta)),
                if (delta > 0)
                  'agencyCommissionPoints': _d(FieldValue.increment(delta)),
              },
              SetOptions(merge: true),
            );
          });
        }
      } catch (_) {
      } finally {
        _isSyncingAgencyGrade = false;
      }
    });
  }

  Widget _buildAgencyDashboardScaffold({
    required String agencyId,
    required String agencyName,
    required String userAvatarUrl,
    required int activeVipFrameLevel,
    required List<dynamic> tags,
    required List<QueryDocumentSnapshot> hostsList,
    required List<QueryDocumentSnapshot> approvedSubAgencies,
    required List<QueryDocumentSnapshot> pendingSubRequests,
    required int totalHostPoints,
    required int todayHostPoints,
    required int totalSubHostPoints,
    required int todaySubHostPoints,
    required int withdrawnPoints,
    required int bonusCommissionPoints,
  }) {
    final int combinedPoints = totalHostPoints + totalSubHostPoints;
    final tier = _getTierForPoints(combinedPoints);
    final String agencyGrade = (tier['grade'] ?? 'D').toString();
    final Color gradeColor = (tier['color'] as Color?) ?? const Color(0xFF2563EB);
    final int tierMin = (tier['min'] as num).toInt();
    final int tierMax = (tier['max'] as num).toInt();
    final double rate = (tier['rate'] as num).toDouble();
    final int currentPct = (rate * 100).round();
    final int nextPct = (((tier['nextRate'] as num).toDouble()) * 100).round();
    final bool isMax25Tier = combinedPoints >= 50000000;

    final int remainingPoints = isMax25Tier ? 0 : max(0, tierMax - combinedPoints);
    final double progress = isMax25Tier
        ? 1.0
        : ((combinedPoints - tierMin) / max(1, tierMax - tierMin))
            .clamp(0.0, 1.0);

    final double myIncomeToday =
        (todayHostPoints * rate) + (todaySubHostPoints * 0.02);
    final int grossCommissionPoints = (totalHostPoints * rate).round() +
        (totalSubHostPoints * 0.02).round() +
        bonusCommissionPoints;
    final int availableCommissionPoints =
        max(0, grossCommissionPoints - withdrawnPoints);
    final double commissionUsd = availableCommissionPoints / _pointsPerUsd;

    _persistSyncedAgencyGradeAndCreditPoints(
      agencyId: agencyId,
      agencyGrade: agencyGrade,
      combinedPoints: combinedPoints,
      currentRate: rate,
      grossCommissionPoints: grossCommissionPoints,
    );
    final ImageProvider? profileAvatar = _resolveAvatarProvider(userAvatarUrl);

    return Scaffold(
      backgroundColor: kBgColor,
      appBar: AppBar(
        backgroundColor: kBgColor,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: kTextDark,
            size: 20,
          ),
          onPressed: () {
            Navigator.pop(context);
          },
        ),
        title: const Text(
          "Agency Center",
          style: TextStyle(
            color: kTextDark,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(
              Icons.help_outline_rounded,
              color: kTextDark,
              size: 23,
            ),
            onPressed: _showRulesSheet,
          ),
        ],
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (pendingSubRequests.isNotEmpty) ...[
              _buildPendingSubRequestsCard(pendingSubRequests),
              const SizedBox(height: 14),
            ],
            Row(
              children: [
                activeVipFrameLevel > 0
                    ? VipAvatarFrame(
                        vipLevel: activeVipFrameLevel,
                        size: 56,
                        showBadge: false,
                        child: profileAvatar != null
                            ? Image(
                                image: profileAvatar,
                                fit: BoxFit.cover,
                                gaplessPlayback: true,
                              )
                            : Container(
                                color: const Color(0xFF2D2216),
                                child: const Icon(
                                  Icons.emoji_events,
                                  color: Color(0xFFFFD700),
                                  size: 24,
                                ),
                              ),
                      )
                    : Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            colors: [
                              Color(0xFF2D2216),
                              Color(0xFF120D08),
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          border: Border.all(
                            color: const Color(0xFFFFD700),
                            width: 2,
                          ),
                        ),
                        child: profileAvatar != null
                            ? ClipOval(
                                child: Image(
                                  image: profileAvatar,
                                  width: 56,
                                  height: 56,
                                  fit: BoxFit.cover,
                                  gaplessPlayback: true,
                                ),
                              )
                            : const Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.emoji_events,
                                    color: Color(0xFFFFD700),
                                    size: 22,
                                  ),
                                  Text(
                                    "KING",
                                    style: TextStyle(
                                      color: Color(0xFFFFD700),
                                      fontSize: 8.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              agencyName,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: kTextDark,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: gradeColor,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              "AGENT · $agencyGrade",
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      GestureDetector(
                        onTap: () {
                          _copyText(agencyId, "Agency ID");
                        },
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              "ID:$agencyId",
                              style: const TextStyle(
                                fontSize: 13,
                                color: kTextMuted,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.copy_rounded,
                              size: 15,
                              color: kTextMuted,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.edit_outlined,
                    color: kTextMuted,
                    size: 22,
                  ),
                  onPressed: () {
                    _showEditNameDialog(agencyId, agencyName);
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kTealGreen,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(23),
                        ),
                      ),
                      onPressed: () {
                        _showInviteHostSheet(agencyId, agencyName);
                      },

child: const Text(
                        "Invite Host",
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kCyanBlue,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(23),
                        ),
                      ),
                      onPressed: () {
                        _showInviteAgencySheet(agencyId);
                      },
                      child: const Text(
                        "Invite Agency",
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            GestureDetector(
              onTap: () {
                _showAgencyTagSheet(agencyId, tags);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    const Text(
                      "Agency Tag",
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: kTextDark,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        children: tags.take(2).map((rawT) {
                          final String t = rawT.toString();
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: kOverviewTileBg,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              t,
                              style: const TextStyle(
                                fontSize: 11,
                                color: kTealGreen,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: kTextMuted,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(

colors: [kMintCardStart, kMintCardEnd],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Text(
                        "My Income Today:",
                        style: TextStyle(
                          fontSize: 14.5,
                          color: kTextDark,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _coinBadge(),
                      const SizedBox(width: 6),
                      Text(
                        _fmtNum(myIncomeToday, decimals: 1),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: kTextDark,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Total Host Points:",
                            style: TextStyle(
                              fontSize: 14.5,
                              color: kTextDark,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Text(
                            "Past 30 Days",
                            style: TextStyle(
                              fontSize: 11,
                              color: kTextMuted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 8),
                      _coinBadge(),
                      const SizedBox(width: 6),
                      Text(
                        _fmtNum(combinedPoints, decimals: 1),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: kTextDark,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text(
                        "Commission Rate",
                        style: TextStyle(
                          fontSize: 14.5,
                          color: kTextDark,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _coinBadge(),
                      const SizedBox(width: 6),
                      Text(
                        "$currentPct%",
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: kTextDark,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),

),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        isMax25Tier
                            ? const Row(
                                children: [
                                  Icon(Icons.workspace_premium_rounded,
                                      color: Color(0xFFD97706), size: 18),
                                  SizedBox(width: 6),
                                  Text(
                                    "Top S-Level Reached! Active Commission: 25%",
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFFD97706),
                                    ),
                                  ),
                                ],
                              )
                            : Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 4,
                                children: [
                                  const Text(
                                    "Still need",
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: kTextDark,
                                    ),
                                  ),
                                  _coinBadge(),
                                  Text(
                                    _fmtNum(remainingPoints, decimals: 1),
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: kTextDark,
                                    ),
                                  ),
                                  const Text(
                                    "to reach next level",
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: kTextDark,
                                    ),
                                  ),
                                  Text(
                                    "$nextPct%",
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: kCoralRed,
                                    ),
                                  ),
                                ],
                              ),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 7,
                            backgroundColor: const Color(0xFFE6ECEF),
                            valueColor: const AlwaysStoppedAnimation(
                              kTealGreen,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                _coinBadge(),
                                const SizedBox(width: 4),
                                Text(
                                  _fmtNum(combinedPoints, decimals: 0),
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: kTextDark,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                _coinBadge(),
                                const SizedBox(width: 4),
                                Text(
                                  _fmtNum(tierMax, decimals: 0),
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: kTextDark,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],

),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: _showRulesSheet,
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF065F46), Color(0xFF00C875)],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: kTealGreen.withOpacity(0.25),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFD700),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text(
                              "UP TO 25% COMMISSION",
                              style: TextStyle(
                                color: Colors.black,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          const SizedBox(height: 5),
                          const Text(
                            "SS-Level Agent\nIncentive Program",
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withOpacity(0.18),
                        border: Border.all(
                            color: const Color(0xFFFFD700), width: 1.5),
                      ),
                      child: const Center(
                        child: Text("🤵💰", style: TextStyle(fontSize: 24)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Overview",
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: kTextDark,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _overviewMetricBox(
                          title: "Host Points",
                          subtitle: "Today",
                          value: _fmtNum(todayHostPoints),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _overviewMetricBox(
                          title: "My Hosts Points",
                          subtitle: "Past 30 Days",
                          value: _fmtNum(totalHostPoints),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _overviewMetricBox(
                          title: "Sub-agent Host Points",
                          subtitle: "Today",
                          value: _fmtNum(todaySubHostPoints),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _overviewMetricBox(
                          title: "Sub-agent Host Points",
                          subtitle: "Past 30 Days",
                          value: _fmtNum(totalSubHostPoints),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _overviewCountBox(
                          title: "Host Number",
                          count: "${hostsList.length}",
                          onTap: () {
                            _showHostsSheet(
                              agencyId,
                              agencyName,
                              hostsList,
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _overviewCountBox(
                          title: "Sub-agency Number",
                          count: "${approvedSubAgencies.length}",
                          onTap: () {
                            _showSubAgenciesSheet(
                              agencyId,
                              approvedSubAgencies,
                              pendingSubRequests,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(

decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  _incomeNavRow(
                    icon: Icons.mic_none_rounded,
                    title: "Host Income",
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => _HostIncomeScreen(
                            agencyId: agencyId,
                            commissionRate: rate,
                            hostsList: hostsList,
                          ),
                        ),
                      );
                    },
                  ),
                  const Divider(
                    height: 1,
                    indent: 50,
                    color: Color(0xFFF0F2F5),
                  ),
                  _incomeNavRow(
                    icon: Icons.verified_user_outlined,
                    title: "Sub-agency Income",
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => _SubAgencyIncomeScreen(
                            parentAgencyId: agencyId,
                            parentRate: rate,
                            approvedSubAgencies: approvedSubAgencies,
                          ),
                        ),
                      );
                    },
                  ),
                  const Divider(
                    height: 1,
                    indent: 50,
                    color: Color(0xFFF0F2F5),
                  ),
                  _incomeNavRow(
                    icon: Icons.pending_outlined,
                    title: "Other income",
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => _OtherIncomeScreen(
                            agencyId: agencyId,
                            bonusCommissionPoints: bonusCommissionPoints,
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Contact Admin",
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: kTextDark,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: const BoxDecoration(
                          color: Color(0xFF25D366),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.chat_rounded,
                          color: Colors.white,
                          size: 22,

),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "WhatsApp",
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: kTextDark,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              kAdminWhatsapp,
                              style: TextStyle(
                                fontSize: 12,
                                color: kTextMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _contactPillButton(
                        onTap: () {
                          _copyText(
                            kAdminWhatsapp,
                            "Admin WhatsApp",
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: const BoxDecoration(
                          color: Color(0xFF2AABEE),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.send_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Telegram",
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: kTextDark,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              kAdminTelegram,
                              style: TextStyle(
                                fontSize: 12,
                                color: kTextMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _contactPillButton(
                        onTap: () {
                          _copyText(
                            kAdminTelegram,
                            "Admin Telegram",
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPendingSubRequestsCard(
      List<QueryDocumentSnapshot> pendingSubRequests) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kOrangeCardStart, width: 1.5),
      ),
      child: Column(

crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.notifications_active_rounded,
                  color: kOrangeCardEnd, size: 22),
              const SizedBox(width: 8),
              Text(
                "Sub-Agency Requests (${pendingSubRequests.length})",
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: kTextDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...pendingSubRequests.map((doc) {
            final Map<String, dynamic> req = doc.data() is Map<String, dynamic>
                ? doc.data() as Map<String, dynamic>
                : {};
            final String subName = (req['name'] ?? 'Sub-Agency').toString();
            final String ownerName = (req['ownerName'] ?? 'Host').toString();
            final String subOwnerUid = (req['ownerUid'] ?? '').toString();
            final String phone = (req['phone'] ?? '').toString();
            final String country = (req['country'] ?? '').toString();

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "$subName (ID: ${doc.id})",
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: kTextDark,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    "Applicant: $ownerName • $country",
                    style: const TextStyle(fontSize: 12, color: kTextMuted),
                  ),
                  Text(
                    "Phone: $phone",
                    style: const TextStyle(fontSize: 12, color: kTextMuted),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: kTealGreen,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () {
                            _respondToSubAgencyRequest(
                              subAgencyId: doc.id,
                              subOwnerUid: subOwnerUid,
                              subAgencyName: subName,
                              agree: true,
                            );
                          },
                          child: const Text("Agree",
                              style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: kCoralRed,
                            side: const BorderSide(color: kCoralRed),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),

),
                          ),
                          onPressed: () {
                            _respondToSubAgencyRequest(
                              subAgencyId: doc.id,
                              subOwnerUid: subOwnerUid,
                              subAgencyName: subName,
                              agree: false,
                            );
                          },
                          child: const Text("Reject",
                              style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildAgentEntryScreen({
    required int myNumericId,
    required String joinedAgencyId,
    required String joinedAgencyName,
    required Map<String, dynamic>? pendingAgencyData,
  }) {
    final bool hasJoinedAgency = joinedAgencyId.isNotEmpty;
    final String appStatus = pendingAgencyData != null
        ? (pendingAgencyData['status'] ?? '').toString().toUpperCase()
        : "";
    bool hasPendingApp = false;
    if (appStatus == 'PENDING') hasPendingApp = true;
    if (appStatus == 'PENDING_PARENT') hasPendingApp = true;
    final bool wasRejected = appStatus == 'REJECTED';

    return Scaffold(
      backgroundColor: kBgColor,
      appBar: AppBar(
        backgroundColor: kBgColor,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: kTextDark,
            size: 20,
          ),
          onPressed: () {
            Navigator.pop(context);
          },
        ),
        title: const Text(
          "Agent Center",
          style: TextStyle(
            color: kTextDark,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
        child: Column(
          children: [
            if (hasPendingApp) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: kOrangeCardStart,
                    width: 1.5,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.hourglass_top_rounded,
                          color: kOrangeCardEnd,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            appStatus == 'PENDING_PARENT'
                                ? "Waiting for Agent Approval"
                                : "Waiting for Admin Dashboard Approval",
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: kTextDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      "Agency Name: ${pendingAgencyData!['name'] ?? ''}",
                      style: const TextStyle(

fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: kTextDark),
                    ),
                    Text(
                      "Agency ID: ${pendingAgencyData['agencyId'] ?? myNumericId}",
                      style: const TextStyle(fontSize: 12.5, color: kTextMuted),
                    ),
                    Text(
                      "Phone: ${pendingAgencyData['phone'] ?? ''} • ${pendingAgencyData['country'] ?? ''}",
                      style: const TextStyle(fontSize: 12.5, color: kTextMuted),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      appStatus == 'PENDING_PARENT'
                          ? "Your agent ($joinedAgencyName) will review and Agree or Reject your request."
                          : "Once approved from the Admin Dashboard, your Agency Center will open automatically.",
                      style: const TextStyle(
                          fontSize: 12, color: kTextMuted, height: 1.35),
                    ),
                  ],
                ),
              ),
            ],
            if (wasRejected) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: kCoralRed,
                    width: 1.5,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.cancel_rounded,
                          color: kCoralRed,
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            "Agency Application Rejected",
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: kTextDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      "Your request was not approved. You can submit a new application below.",
                      style: TextStyle(
                          fontSize: 12, color: kTextMuted, height: 1.35),
                    ),
                  ],
                ),
              ),
            ],
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [kPurpleBannerStart, kPurpleBannerEnd],
                        begin: Alignment.centerLeft,

end: Alignment.centerRight,
                      ),
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(18),
                      ),
                    ),
                    child: const Text(
                      "My Agent",
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 18,
                    ),
                    child: hasJoinedAgency
                        ? Row(
                            children: [
                              Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0xFF2D2216),
                                      Color(0xFF120D08),
                                    ],
                                  ),
                                  border: Border.all(
                                    color: const Color(0xFFFFD700),
                                    width: 1.8,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.emoji_events,
                                  color: Color(0xFFFFD700),
                                  size: 26,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      joinedAgencyName.isNotEmpty
                                          ? joinedAgencyName
                                          : "Agency",
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        color: kTextDark,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      "ID:$joinedAgencyId",
                                      style: const TextStyle(
                                        fontSize: 13,
                                        color: kTextMuted,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Text(
                                "Joined",
                                style: TextStyle(
                                  color: Color(0xFF2B6CB0),
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          )
                        : Row(
                            children: [

Container(
                                width: 50,
                                height: 50,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: kOverviewTileBg,
                                  border: Border.all(
                                    color: kTealGreen.withOpacity(0.35),
                                  ),
                                ),
                                child: const Icon(
                                  Icons.groups_rounded,
                                  color: kTealGreen,
                                  size: 26,
                                ),
                              ),
                              const SizedBox(width: 14),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      "Join an Agency",
                                      style: TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.bold,
                                        color: kTextDark,
                                      ),
                                    ),
                                    SizedBox(height: 3),
                                    Text(
                                      "Paste invite link or Agency ID",
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: kTextMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: kTealGreen,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 10,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                ),
                                onPressed: () {
                                  _showJoinAgencyDialog(
                                      myNumericId: myNumericId);
                                },
                                child: const Text(
                                  "Join",
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [kOrangeCardStart, kOrangeCardEnd],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),

borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: kOrangeCardEnd.withOpacity(0.28),
                    blurRadius: 12,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 6,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "I am an agent",
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: kOrangeCardEnd,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: hasPendingApp
                              ? null
                              : () {
                                  _openCreateAgencyForm(
                                    myNumericId: myNumericId,
                                    joinedAgencyId: joinedAgencyId,
                                    joinedAgencyName: joinedAgencyName,
                                  );
                                },
                          child: Text(
                            hasPendingApp
                                ? "Application Pending"
                                : "Create An Agency",
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 4,
                    child: Container(
                      height: 110,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.16),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.monetization_on_rounded,
                            color: Color(0xFFFFF59D),
                            size: 46,
                          ),
                          SizedBox(height: 6),
                          Icon(
                            Icons.thumb_up_alt_rounded,
                            color: Colors.white,
                            size: 28,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(

color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.03),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: kOverviewTileBg,
                      border: Border.all(color: kTealGreen.withOpacity(0.3)),
                    ),
                    child: const Icon(
                      Icons.support_agent_rounded,
                      color: kTealGreen,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      "Customer Support",
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.bold,
                        color: kTextDark,
                      ),
                    ),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1BC5BD),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _showSupportSheet,
                    child: const Text(
                      "Contact",
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _overviewMetricBox({
    required String title,
    required String subtitle,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kOverviewTileBg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 12.5,
              color: kTextDark,
              fontWeight: FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 10.5, color: kTextMuted),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _coinBadge(),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  value,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: kTextDark,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _overviewCountBox({
    required String title,

required String count,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: kOverviewTileBg,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: kTextDark,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: kTextMuted,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              count,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: kTextDark,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _incomeNavRow({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) {
    return ListTile(
      onTap: onTap,
      leading: Icon(icon, color: kTextDark, size: 22),
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
          color: kTextDark,
        ),
      ),
      trailing: const Icon(Icons.chevron_right_rounded, color: kTextMuted),
    );
  }

  Widget _contactPillButton({required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFE3F8F1),
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Text(
          "Contact",
          style: TextStyle(
            color: Color(0xFF00A86B),
            fontWeight: FontWeight.bold,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}


// ============================================================================
// 1. HOST INCOME SCREEN (Matches video_1.mp4 00:12 - 00:14)
// ============================================================================
class _HostIncomeScreen extends StatefulWidget {
  final String agencyId;
  final double commissionRate;
  final List<QueryDocumentSnapshot> hostsList;

  const _HostIncomeScreen({
    required this.agencyId,
    required this.commissionRate,
    required this.hostsList,
  });

  @override
  State<_HostIncomeScreen> createState() => _HostIncomeScreenState();
}

class _HostIncomeScreenState extends State<_HostIncomeScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = "";
  DateTime? _selectedDate;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _fmt(num v) {
    final double d = v.toDouble();
    if (d == d.roundToDouble()) return d.toInt().toString();
    return d.toStringAsFixed(2);
  }

  Widget _coinIcon() {
    return Container(
      width: 16,
      height: 16,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [Color(0xFF00D2FF), Color(0xFF00C875)],
        ),
      ),
      child: const Center(
        child: Text(
          "N",
          style: TextStyle(
            color: Colors.white,
            fontSize: 9.5,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Map<String, dynamic>> rows = [];
    double totalGiftIncome = 0;

    for (final doc in widget.hostsList) {
      final d = doc.data() is Map<String, dynamic>
          ? doc.data() as Map<String, dynamic>
          : <String, dynamic>{};
      final String name = (d['name'] ?? d['nickname'] ?? 'Host').toString();
      final int numId = (d['numericId'] as num?)?.toInt() ?? 0;
      if (_searchQuery.isNotEmpty &&
          !numId.toString().contains(_searchQuery) &&
          !name.toLowerCase().contains(_searchQuery.toLowerCase())) {
        continue;
      }

      int pts = (d['points'] as num?)?.toInt() ?? 0;
      final int dia = (d['diamonds'] as num?)?.toInt() ?? 0;
      final int rec = (d['receivedGiftPoints'] as num?)?.toInt() ?? 0;
      if (dia > pts) pts = dia;
      if (rec > pts) pts = rec;

      final int mins = (d['todayMicMinutes'] as num?)?.toInt() ??
          (d['totalMicMinutes'] as num?)?.toInt() ??
          0;
      final String levelTag = (d['hostLevel'] ?? 'L').toString();

      totalGiftIncome += pts;
      rows.add({
        'name': name,
        'numericId': numId,
        'level': levelTag,
        'mins': mins,
        'points': pts,
      });
    }

    rows.sort((a, b) => (b['points'] as int).compareTo(a['points'] as int));
    final double totalCommission = totalGiftIncome * widget.commissionRate;
    final String dateLabel = _selectedDate == null
        ? "Last 6 Days\nExcluding today"
        : "${_selectedDate!.year}-${_selectedDate!.month.toString().padLeft(2, '0')}-${_selectedDate!.day.toString().padLeft(2, '0')}";

    return Scaffold(
      backgroundColor: const Color(0xFFF3F5F7),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new,
              color: Color(0xFF182026), size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          "Host",
          style: TextStyle(
            color: Color(0xFF182026),
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F5F7),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.search,
                            color: Color(0xFF7A869A), size: 19),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _searchCtrl,
                            onChanged: (v) =>
                                setState(() => _searchQuery = v.trim()),
                            decoration: const InputDecoration(
                              hintText: "Enter User ID",
                              hintStyle: TextStyle(
                                  color: Color(0xFF7A869A), fontSize: 13),
                              border: InputBorder.none,
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                GestureDetector(
                  onTap: () =>
                      setState(() => _searchQuery = _searchCtrl.text.trim()),
                  child: const Text(
                    "Search",
                    style: TextStyle(
                      color: Color(0xFF182026),
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.all(14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFFFF8DC), Color(0xFFFFF1B8)],
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF00C875),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        dateLabel,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    GestureDetector(
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _selectedDate ?? DateTime.now(),
                          firstDate: DateTime(2025),
                          lastDate: DateTime(2030),
                        );
                        if (picked != null) {
                          setState(() => _selectedDate = picked);
                        }
                      },
                      child: const Row(
                        children: [
                          Icon(Icons.calendar_today_outlined,
                              size: 16, color: Color(0xFF182026)),
                          SizedBox(width: 5),
                          Text(
                            "Select Date",
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                              color: Color(0xFF182026),
                            ),
                          ),
                          Icon(Icons.arrow_drop_down,
                              color: Color(0xFF182026)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              _coinIcon(),
                              const SizedBox(width: 6),
                              Text(
                                _fmt(totalGiftIncome),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF182026),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          const Text(
                            "Gift Income",
                            style: TextStyle(
                                fontSize: 11.5, color: Color(0xFF7A869A)),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              _coinIcon(),
                              const SizedBox(width: 6),
                              Text(
                                _fmt(totalCommission),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF182026),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            "Commission (${(widget.commissionRate * 100).round()}%)",
                            style: const TextStyle(
                                fontSize: 11.5, color: Color(0xFF7A869A)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                "Last 6 Days",
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF182026),
                ),
              ),
            ),
          ),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 14),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: const BoxDecoration(
              color: Color(0xFF00A86B),
              borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
            ),
            child: const Row(
              children: [
                SizedBox(
                  width: 42,
                  child: Text("Rank",
                      style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12)),
                ),
                Expanded(
                  child: Text("Host",
                      style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12)),
                ),
                SizedBox(
                  width: 48,
                  child: Text("Level",
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12)),
                ),
                SizedBox(
                  width: 78,
                  child: Text("Live\nDuration",
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 11.5)),
                ),
              ],
            ),
          ),
          Expanded(
            child: rows.isEmpty
                ? const Center(
                    child: Text("No more data",
                        style: TextStyle(color: Color(0xFF7A869A))),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    itemCount: rows.length + 1,
                    itemBuilder: (ctx, idx) {
                      if (idx == rows.length) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: Text("No more data",
                                style: TextStyle(
                                    color: Color(0xFF7A869A), fontSize: 12)),
                          ),
                        );
                      }
                      final r = rows[idx];
                      return Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 11),
                        decoration: BoxDecoration(
                          color: idx % 2 == 0
                              ? Colors.white
                              : const Color(0xFFEAF7F3),
                          border: const Border(
                            bottom: BorderSide(color: Color(0xFFE6ECEF)),
                          ),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 42,
                              child: Text(
                                "${idx + 1}",
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    r['name'].toString(),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    "ID:${r['numericId']}",
                                    style: const TextStyle(
                                        color: Color(0xFF7A869A),
                                        fontSize: 11),
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(
                              width: 48,
                              child: Text(
                                r['level'].toString(),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                            ),
                            SizedBox(
                              width: 78,
                              child: Text(
                                "${r['mins']} mins",
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600, fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 2. SUB-AGENCY INCOME SCREEN (Matches video_1.mp4 00:28 - 00:40)
// ============================================================================
class _SubAgencyIncomeScreen extends StatefulWidget {
  final String parentAgencyId;
  final double parentRate;
  final List<QueryDocumentSnapshot> approvedSubAgencies;

  const _SubAgencyIncomeScreen({
    required this.parentAgencyId,
    required this.parentRate,
    required this.approvedSubAgencies,
  });

  @override
  State<_SubAgencyIncomeScreen> createState() => _SubAgencyIncomeScreenState();
}

class _SubAgencyIncomeScreenState extends State<_SubAgencyIncomeScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = "";

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _fmt(num v) {
    final double d = v.toDouble();
    if (d == d.roundToDouble()) return d.toInt().toString();
    return d.toStringAsFixed(2);
  }

  double _rateForSubPoints(int pts) {
    if (pts >= 50000000) return 0.25;
    if (pts >= 15000000) return 0.20;
    if (pts >= 5000000) return 0.15;
    if (pts >= 2000000) return 0.12;
    return 0.04;
  }

  Widget _coinIcon() {
    return Container(
      width: 15,
      height: 15,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [Color(0xFF00D2FF), Color(0xFF00C875)],
        ),
      ),
      child: const Center(
        child: Text(
          "N",
          style: TextStyle(
            color: Colors.white,
            fontSize: 9,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Map<String, dynamic>> subRows = [];
    double totalMySubCommission = 0;

    for (final doc in widget.approvedSubAgencies) {
      final d = doc.data() is Map<String, dynamic>
          ? doc.data() as Map<String, dynamic>
          : <String, dynamic>{};
      final String subName = (d['name'] ?? 'Sub-agency').toString();
      final String subId = (d['agencyId'] ?? doc.id).toString();
      if (_searchQuery.isNotEmpty &&
          !subId.contains(_searchQuery) &&
          !subName.toLowerCase().contains(_searchQuery.toLowerCase())) {
        continue;
      }

      final int hostCount = (d['totalHosts'] as num?)?.toInt() ?? 0;
      final int recent30Pts =
          (d['combinedAgencyPoints'] as num?)?.toInt() ??
              (d['totalHostPoints'] as num?)?.toInt() ??
              0;
      final double subRate = _rateForSubPoints(recent30Pts);
      final double subCommission = recent30Pts * subRate;
      final double myCommission = recent30Pts * 0.02;

      totalMySubCommission += myCommission;
      subRows.add({
        'name': subName,
        'id': subId,
        'hostCount': hostCount,
        'recent30Pts': recent30Pts,
        'subRate': subRate,
        'subCommission': subCommission,
        'myCommission': myCommission,
      });
    }

    subRows.sort(
        (a, b) => (b['recent30Pts'] as int).compareTo(a['recent30Pts'] as int));

    return Scaffold(
      backgroundColor: const Color(0xFFF3F5F7),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new,
              color: Color(0xFF182026), size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          "Sub-agency",
          style: TextStyle(
            color: Color(0xFF182026),
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F5F7),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.search,
                            color: Color(0xFF7A869A), size: 19),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _searchCtrl,
                            onChanged: (v) =>
                                setState(() => _searchQuery = v.trim()),
                            decoration: const InputDecoration(
                              hintText: "Enter User ID",
                              hintStyle: TextStyle(
                                  color: Color(0xFF7A869A), fontSize: 13),
                              border: InputBorder.none,
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                GestureDetector(
                  onTap: () =>
                      setState(() => _searchQuery = _searchCtrl.text.trim()),
                  child: const Text(
                    "Search",
                    style: TextStyle(
                      color: Color(0xFF182026),
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.all(14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFFFF8DC), Color(0xFFFFF1B8)],
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF00C875),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        "Last 29 Days\nExcluding today",
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Row(
                      children: [
                        Icon(Icons.calendar_today_outlined,
                            size: 16, color: Color(0xFF182026)),
                        SizedBox(width: 5),
                        Text(
                          "Date selection",
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: Color(0xFF182026),
                          ),
                        ),
                        Icon(Icons.arrow_drop_down, color: Color(0xFF182026)),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _coinIcon(),
                    const SizedBox(width: 6),
                    Text(
                      _fmt(totalMySubCommission),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF182026),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                const Text(
                  "Commission",
                  style: TextStyle(fontSize: 11.5, color: Color(0xFF7A869A)),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                "Last 30 Days Data",
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF182026),
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: SizedBox(
                width: 690,
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 10),
                      decoration: const BoxDecoration(
                        color: Color(0xFF00A86B),
                        borderRadius:
                            BorderRadius.vertical(top: Radius.circular(10)),
                      ),
                      child: const Row(
                        children: [
                          SizedBox(
                              width: 44,
                              child: Text("Rank",
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11.5))),
                          SizedBox(
                              width: 140,
                              child: Text("Sub-agency",
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11.5))),
                          SizedBox(
                              width: 72,
                              child: Text("Host\nNumber",
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          SizedBox(
                              width: 115,
                              child: Text("Recent 30 Days\nHost Income",
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          SizedBox(
                              width: 85,
                              child: Text("Commission\nRate",
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          SizedBox(
                              width: 105,
                              child: Text("Commission",
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11.5))),
                          SizedBox(
                              width: 105,
                              child: Text("My Commission",
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11.5))),
                        ],
                      ),
                    ),
                    Expanded(
                      child: subRows.isEmpty
                          ? const Center(
                              child: Text("No more data",
                                  style: TextStyle(color: Color(0xFF7A869A))),
                            )
                          : ListView.builder(
                              itemCount: subRows.length + 1,
                              itemBuilder: (ctx, idx) {
                                if (idx == subRows.length) {
                                  return const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 16),
                                    child: Center(
                                      child: Text("No more data",
                                          style: TextStyle(
                                              color: Color(0xFF7A869A),
                                              fontSize: 12)),
                                    ),
                                  );
                                }
                                final r = subRows[idx];
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 11),
                                  decoration: BoxDecoration(
                                    color: idx % 2 == 0
                                        ? Colors.white
                                        : const Color(0xFFEAF7F3),
                                    border: const Border(
                                      bottom:
                                          BorderSide(color: Color(0xFFE6ECEF)),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 44,
                                        child: Text("${idx + 1}",
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12.5)),
                                      ),
                                      SizedBox(
                                        width: 140,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(r['name'].toString(),
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 12.5),
                                                maxLines: 1,
                                                overflow:
                                                    TextOverflow.ellipsis),
                                            Text("ID: ${r['id']}",
                                                style: const TextStyle(
                                                    color: Color(0xFF7A869A),
                                                    fontSize: 10.5)),
                                          ],
                                        ),
                                      ),
                                      SizedBox(
                                        width: 72,
                                        child: Text("${r['hostCount']}",
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12.5)),
                                      ),
                                      SizedBox(
                                        width: 115,
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            _coinIcon(),
                                            const SizedBox(width: 4),
                                            Text(_fmt(r['recent30Pts'] as num),
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 12)),
                                          ],
                                        ),
                                      ),
                                      SizedBox(
                                        width: 85,
                                        child: Text(
                                            (r['subRate'] as double)
                                                .toStringAsFixed(2),
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                                fontSize: 12)),
                                      ),
                                      SizedBox(
                                        width: 105,
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            _coinIcon(),
                                            const SizedBox(width: 4),
                                            Text(
                                                _fmt(
                                                    r['subCommission'] as num),
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 12)),
                                          ],
                                        ),
                                      ),
                                      SizedBox(
                                        width: 105,
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            _coinIcon(),
                                            const SizedBox(width: 4),
                                            Text(
                                                _fmt(r['myCommission'] as num),
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 12)),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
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
  }
}

// ============================================================================
// 3. OTHER INCOME SCREEN (Matches video_1.mp4 00:18 - 00:22)
// ============================================================================
class _OtherIncomeScreen extends StatefulWidget {
  final String agencyId;
  final int bonusCommissionPoints;

  const _OtherIncomeScreen({
    required this.agencyId,
    required this.bonusCommissionPoints,
  });

  @override
  State<_OtherIncomeScreen> createState() => _OtherIncomeScreenState();
}

class _OtherIncomeScreenState extends State<_OtherIncomeScreen> {
  String _selectedType = "ALL";
  DateTime _selectedDate = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final String dateStr =
        "${_selectedDate.year}-${_selectedDate.month.toString().padLeft(2, '0')}-${_selectedDate.day.toString().padLeft(2, '0')}";

    return Scaffold(
      backgroundColor: const Color(0xFFF3F5F7),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new,
              color: Color(0xFF182026), size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          "Other income",
          style: TextStyle(
            color: Color(0xFF182026),
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _selectedType,
                    items: const [
                      DropdownMenuItem(value: "ALL", child: Text("ALL")),
                      DropdownMenuItem(value: "BONUS", child: Text("BONUS")),
                      DropdownMenuItem(value: "EVENT", child: Text("EVENT")),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedType = v);
                    },
                  ),
                ),
                GestureDetector(
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _selectedDate,
                      firstDate: DateTime(2025),
                      lastDate: DateTime(2030),
                    );
                    if (picked != null) setState(() => _selectedDate = picked);
                  },
                  child: Row(
                    children: [
                      const Icon(Icons.calendar_today_outlined,
                          size: 16, color: Color(0xFF182026)),
                      const SizedBox(width: 6),
                      Text(
                        dateStr,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF182026),
                        ),
                      ),
                      const Icon(Icons.arrow_drop_down,
                          color: Color(0xFF182026)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: widget.bonusCommissionPoints <= 0
                ? const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.inventory_2_outlined,
                            size: 62, color: Colors.black26),
                        SizedBox(height: 10),
                        Text(
                          "no data",
                          style: TextStyle(
                            color: Color(0xFF7A869A),
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              "Agency Incentive Bonus",
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                            Text(
                              "+${widget.bonusCommissionPoints} pts",
                              style: const TextStyle(
                                color: Color(0xFF00C875),
                                fontWeight: FontWeight.w900,
                                fontSize: 15,
                              ),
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
  }
}
