import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'messages_screen.dart';
// TODO: የVoice Chat Room screen ፋይልህን እዚህ import አድርግ (ለምሳሌ: import 'voice_room_screen.dart';)

class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key});

  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  final User? _currentUser = FirebaseAuth.instance.currentUser;
  final TextEditingController _detailController = TextEditingController();
  final TextEditingController _contactController = TextEditingController();
  final ImagePicker _imagePicker = ImagePicker();

  int _selectedCategoryIndex = 0;
  bool _isSubmitting = false;
  bool _isOpeningChat = false;
  String _screenshotBase64 = "";
  String _screenshotName = "";

  static const String kOfficialTelegram = "kediroumer";
  static const String kOfficialWhatsapp = "251993105987";
  static const String kOfficialEmail = "support@nilevoiceapp.com";
  static const int kAdminNumericId = 100001;
  static const int kSupportRoomId = 100089;

  final List<String> _issueCategories = const [
    "Recharge Issue",
    "Account / Security",
    "Room & Voice",
    "Report User",
    "Other Feedback",
  ];

  static const Color bgColor = Color(0xFFF5EFEB);
  static const Color cardBg = Colors.white;
  static const Color primaryBrown = Color(0xFF3E2723);
  static const Color accentGold = Color(0xFFD49B42);
  static const Color borderColor = Color(0xFFE2D6C5);
  static const Color buttonDark = Color(0xFF4A3528);

  @override
  void dispose() {
    _detailController.dispose();
    _contactController.dispose();
    super.dispose();
  }

  void _showToast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: primaryBrown,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _pickTicketScreenshot() async {
    try {
      final XFile? picked = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 900,
        maxHeight: 900,
        imageQuality: 72,
      );
      if (picked == null) return;
      final Uint8List bytes = await picked.readAsBytes();
      if (bytes.length > 850000) {
        _showToast("Image is too large. Please select a smaller screenshot.");
        return;
      }
      final String encoded = "data:image/jpeg;base64,${base64Encode(bytes)}";
      if (mounted) {
        setState(() {
          _screenshotBase64 = encoded;
          _screenshotName = picked.name;
        });
      }
    } catch (e) {
      _showToast("Could not select image: $e");
    }
  }

  Future<void> _openSupportRoom100089() async {
    if (_isOpeningChat) return;
    final user = _currentUser;
    if (user == null) {
      _showToast("Please log in to join Support Room.");
      return;
    }

    setState(() => _isOpeningChat = true);

    try {
      final db = FirebaseFirestore.instance;
      final roomRef = db.collection('rooms').doc(kSupportRoomId.toString());
      final roomSnap = await roomRef.get();

      if (!roomSnap.exists) {
        await roomRef.set({
          'roomId': kSupportRoomId,
          'title': 'Official Support Room',
          'isActive': true,
          'maxSeats': 30,
          'createdAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } else {
        await roomRef.set({
          'roomId': kSupportRoomId,
          'isActive': true,
        }, SetOptions(merge: true));
      }

      if (!mounted) return;

      // TODO: ከታች ያለውን YourVoiceRoomScreen በእውነተኛው የVoice Room screen ስምህ ቀይር
      // ለምሳሌ:
      // await Navigator.push(
      //   context,
      //   MaterialPageRoute(
      //     builder: (_) => VoiceChatRoomScreen(roomId: kSupportRoomId),
      //   ),
      // );
      _showToast("Support Room ID: $kSupportRoomId ready.");
    } catch (e) {
      _showToast("Unable to open room $kSupportRoomId: $e");
    } finally {
      if (mounted) {
        setState(() => _isOpeningChat = false);
      }
    }
  }

  Future<void> _openLiveSupportChat() async {
    if (_isOpeningChat) return;
    final user = _currentUser;
    if (user == null) {
      _showToast("Please log in to chat with Customer Support.");
      return;
    }

    setState(() => _isOpeningChat = true);

    try {
      final db = FirebaseFirestore.instance;
      String supportUid = "";
      String supportName = "Official Customer Support";
      String supportAvatar = "";

      QuerySnapshot adminQuery = await db
          .collection('users')
          .where('isSuperAdmin', isEqualTo: true)
          .limit(1)
          .get();

      if (adminQuery.docs.isEmpty) {
        adminQuery = await db
            .collection('users')
            .where('role', isEqualTo: 'admin')
            .limit(1)
            .get();
      }

      if (adminQuery.docs.isEmpty) {
        adminQuery = await db
            .collection('users')
            .where('numericId', isEqualTo: kAdminNumericId)
            .limit(1)
            .get();
      }

      if (adminQuery.docs.isNotEmpty) {
        final adminDoc = adminQuery.docs.first;
        final aData = adminDoc.data() as Map<String, dynamic>? ?? {};
        supportUid = adminDoc.id;
        final String dbAdminName =
            (aData['name'] ?? aData['nickname'] ?? '').toString().trim();
        if (dbAdminName.isNotEmpty) {
          supportName = "$dbAdminName (Support)";
        }
        supportAvatar =
            (aData['avatarUrl'] ?? aData['photoURL'] ?? '').toString();
      } else {
        supportUid = "official_support_desk";
      }

      if (supportUid == user.uid) {
        _showToast("You are logged in as the Official Support Admin.");
        return;
      }

      final mySnap = await db.collection('users').doc(user.uid).get();
      final myData = mySnap.data() ?? {};
      final String myName =
          (myData['name'] ?? myData['nickname'] ?? 'User').toString();
      final String myAvatar =
          (myData['avatarUrl'] ?? myData['photoURL'] ?? '').toString();

      final ids = [user.uid, supportUid]..sort();
      final String chatId = "${ids[0]}_${ids[1]}";
      await db.collection('direct_chats').doc(chatId).set({
        'participants': [user.uid, supportUid],
        'participantNames': {
          user.uid: myName,
          supportUid: supportName,
        },
        'participantAvatars': {
          user.uid: myAvatar,
          supportUid: supportAvatar,
        },
        'isSupportChat': true,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => DirectChatScreen(
            myUid: user.uid,
            peerUid: supportUid,
            peerName: supportName,
            peerAvatar: supportAvatar,
          ),
        ),
      );
    } catch (e) {
      _showToast("Unable to open chat: $e");
    } finally {
      if (mounted) {
        setState(() => _isOpeningChat = false);
      }
    }
  }

  Future<void> _launchSocialSupport(String channel) async {
    List<Uri> targets = [];
    String fallbackCopy = "";

    if (channel == "Telegram") {
      fallbackCopy = "@$kOfficialTelegram";
      targets = [
        Uri.parse("tg://resolve?domain=$kOfficialTelegram"),
        Uri.parse("https://t.me/$kOfficialTelegram"),
      ];
    } else if (channel == "WhatsApp") {
      fallbackCopy = "+$kOfficialWhatsapp";
      targets = [
        Uri.parse("whatsapp://send?phone=$kOfficialWhatsapp"),
        Uri.parse("https://wa.me/$kOfficialWhatsapp"),
      ];
    } else {
      fallbackCopy = kOfficialEmail;
      targets = [
        Uri.parse("mailto:$kOfficialEmail?subject=NILE%20Live%20Support"),
      ];
    }

    bool launched = false;
    for (final uri in targets) {
      try {
        final bool ok = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
        if (ok) {
          launched = true;
          break;
        }
      } catch (_) {}
    }

    if (!launched && fallbackCopy.isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: fallbackCopy));
      _showToast("$channel contact copied: $fallbackCopy");
    }
  }

  Future<void> _submitTicket() async {
    final detailText = _detailController.text.trim();
    if (detailText.isEmpty) {
      _showToast("Please describe your issue before submitting.");
      return;
    }

    if (_currentUser == null) {
      _showToast("Please log in to submit a ticket.");
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final db = FirebaseFirestore.instance;
      final userDoc = await db
          .collection('users')
          .doc(_currentUser!.uid)
          .get();

      final userData = userDoc.data() ?? {};
      final String userName =
          (userData['name'] ?? userData['displayName'] ?? "User").toString();
      final String userNumericId =
          (userData['numericId'] ?? userData['id'] ?? "Unknown").toString();
      final String category = _issueCategories[_selectedCategoryIndex];
      final String contactInfo = _contactController.text.trim();

      final ticketRef = db.collection('support_tickets').doc();
      await ticketRef.set({
        'ticketId': ticketRef.id,
        'uid': _currentUser!.uid,
        'userName': userName,
        'userNumericId': userNumericId,
        'category': category,
        'detail': detailText,
        'contactInfo': contactInfo,
        'screenshotUrl': _screenshotBase64,
        'adminReply': '',
        'status': 'open',
        'createdAt': FieldValue.serverTimestamp(),
      });

      _detailController.clear();
      _contactController.clear();
      if (mounted) {
        setState(() {
          _screenshotBase64 = "";
          _screenshotName = "";
        });
      }
      _showToast("Ticket submitted successfully. Admin will reply shortly.");
    } catch (e) {
      _showToast("Failed to submit ticket: $e");
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  void _showTicketHistory() {
    if (_currentUser == null) {
      _showToast("Please log in first.");
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        height: MediaQuery.of(context).size.height * 0.78,
        decoration: const BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              "Ticket History & Admin Replies",
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: primaryBrown,
              ),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('support_tickets')
                    .where('uid', isEqualTo: _currentUser!.uid)
                    .limit(40)
                    .snapshots(),
                builder: (context, snapshot) {
                  if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                    return const Center(
                      child: Text(
                        "No tickets submitted yet.",
                        style: TextStyle(color: Colors.black45, fontSize: 13),
                      ),
                    );
                  }

                  final docs = snapshot.data!.docs.toList();
                  docs.sort((a, b) {
                    final mA = a.data() as Map<String, dynamic>? ?? {};
                    final mB = b.data() as Map<String, dynamic>? ?? {};
                    final tA = mA['createdAt'];
                    final tB = mB['createdAt'];
                    if (tA is Timestamp && tB is Timestamp) {
                      return tB.compareTo(tA);
                    }
                    return 0;
                  });

                  return ListView.builder(
                    itemCount: docs.length,
                    itemBuilder: (context, idx) {
                      final data =
                          docs[idx].data() as Map<String, dynamic>? ?? {};
                      final String category =
                          (data['category'] ?? "General").toString();
                      final String detail = (data['detail'] ?? "").toString();
                      final String status =
                          (data['status'] ?? "open").toString().toLowerCase();
                      final String adminReply =
                          (data['adminReply'] ?? "").toString().trim();
                      final bool hasScreenshot =
                          (data['screenshotUrl'] ?? "").toString().isNotEmpty;

                      final bool isResolved =
                          status == "resolved" || status == "closed";

                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: borderColor),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      category,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13.5,
                                        color: primaryBrown,
                                      ),
                                    ),
                                    if (hasScreenshot) ...[
                                      const SizedBox(width: 6),
                                      const Icon(Icons.image_rounded,
                                          size: 14, color: accentGold),
                                    ],
                                  ],
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: isResolved
                                        ? const Color(0xFF107C41)
                                        : accentGold,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    status.toUpperCase(),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              detail,
                              style: const TextStyle(
                                  fontSize: 12.5, color: Colors.black87),
                            ),
                            if (adminReply.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE8F5E9),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                      color: const Color(0xFF107C41)
                                          .withOpacity(0.35)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      "Staff Reply:",
                                      style: TextStyle(
                                        color: Color(0xFF107C41),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      adminReply,
                                      style: const TextStyle(
                                        color: primaryBrown,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showFaqDetail(String question, String answer) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: bgColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          question,
          style: const TextStyle(
              color: primaryBrown, fontSize: 15, fontWeight: FontWeight.bold),
        ),
        content: Text(
          answer,
          style:
              const TextStyle(color: Colors.black87, fontSize: 13, height: 1.4),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: buttonDark,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Got It", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: primaryBrown, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          "Customer Service & Help",
          style: TextStyle(
            color: primaryBrown,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.history, color: primaryBrown),
            tooltip: "Ticket History",
            onPressed: _showTicketHistory,
          ),
        ],
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Support Room 100089 Banner
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF4A3528), Color(0xFF6D5446)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.08),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.support_agent,
                        color: Colors.white, size: 28),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Online Support 24/7",
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          "Join Support Room ID: $kSupportRoomId",
                          style: TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accentGold,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      elevation: 0,
                    ),
                    onPressed: _isOpeningChat ? null : _openSupportRoom100089,
                    child: _isOpeningChat
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.black),
                          )
                        : const Text(
                            "Chat Now",
                            style: TextStyle(
                              color: Colors.black,
                              fontWeight: FontWeight.bold,
                              fontSize: 11.5,
                            ),
                          ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 22),

            // 2. FAQ Section
            const Text(
              "Frequently Asked Questions",
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: primaryBrown,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                children: [
                  _buildFaqItem(
                    "Recharge delayed? How to recover coins?",
                    "If your coins do not arrive within 5 minutes, please attach your Binance payment screenshot and Transaction Reference ID under Recharge Issue.",
                  ),
                  const Divider(height: 1, color: Color(0xFFEFE6DE)),
                  _buildFaqItem(
                    "How to become an official host or agent?",
                    "Navigate to Agency Center to create an agency or join an active Agency ID. You can also contact support directly via Telegram or WhatsApp.",
                  ),
                  const Divider(height: 1, color: Color(0xFFEFE6DE)),
                  _buildFaqItem(
                    "Voice stutter or microphone permissions guide",
                    "Ensure microphone permission is granted in OS settings. If audio lags, switch to a stable Wi-Fi or 4G/5G connection.",
                  ),
                  const Divider(height: 1, color: Color(0xFFEFE6DE)),
                  _buildFaqItem(
                    "Community safety and rules violation policy",
                    "Harmful content, harassment, and fraudulent recharge operations result in permanent device and account suspension.",
                  ),
                ],
              ),
            ),

            const SizedBox(height: 22),

            // 3. Feedback Ticket Form
            const Text(
              "Submit a Ticket / Report",
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: primaryBrown,
              ),
            ),
            const SizedBox(height: 10),

            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: List.generate(_issueCategories.length, (idx) {
                  final isSelected = _selectedCategoryIndex == idx;
                  return GestureDetector(
                    onTap: () => setState(() => _selectedCategoryIndex = idx),
                    child: Container(
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: isSelected ? buttonDark : cardBg,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isSelected ? buttonDark : borderColor,
                        ),
                      ),
                      child: Text(
                        _issueCategories[idx],
                        style: TextStyle(
                          color: isSelected ? Colors.white : primaryBrown,
                          fontSize: 12,
                          fontWeight:
                              isSelected ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),

            const SizedBox(height: 14),

            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: borderColor),
              ),
              child: TextField(
                controller: _detailController,
                maxLines: 4,
                style: const TextStyle(color: primaryBrown),
                decoration: const InputDecoration(
                  hintText:
                      "Describe your issue in detail (e.g. Transaction ID, Room ID)...",
                  hintStyle: TextStyle(color: Colors.black38, fontSize: 12.5),
                  border: InputBorder.none,
                ),
              ),
            ),

            const SizedBox(height: 12),

            // Screenshot Proof Picker
            GestureDetector(
              onTap: _pickTicketScreenshot,
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _screenshotBase64.isNotEmpty
                        ? const Color(0xFF107C41)
                        : borderColor,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _screenshotBase64.isNotEmpty
                          ? Icons.check_circle_rounded
                          : Icons.add_photo_alternate_rounded,
                      color: _screenshotBase64.isNotEmpty
                          ? const Color(0xFF107C41)
                          : accentGold,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _screenshotBase64.isNotEmpty
                            ? "Attached: $_screenshotName"
                            : "Attach Screenshot / Payment Proof (Optional)",
                        style: TextStyle(
                          color: _screenshotBase64.isNotEmpty
                              ? const Color(0xFF107C41)
                              : primaryBrown,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (_screenshotBase64.isNotEmpty)
                      GestureDetector(
                        onTap: () => setState(() {
                          _screenshotBase64 = "";
                          _screenshotName = "";
                        }),
                        child: const Icon(Icons.close_rounded,
                            size: 18, color: Colors.black45),
                      ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 12),

            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderColor),
              ),
              child: TextField(
                controller: _contactController,
                style: const TextStyle(color: primaryBrown),
                decoration: const InputDecoration(
                  hintText: "Contact Phone / Telegram ID (Optional)",
                  hintStyle: TextStyle(color: Colors.black38, fontSize: 12),
                  border: InputBorder.none,
                ),
              ),
            ),

            const SizedBox(height: 18),

            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF107C41),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  elevation: 0,
                ),
                onPressed: _isSubmitting ? null : _submitTicket,
                child: _isSubmitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Text(
                        "Submit Ticket",
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
            ),

            const SizedBox(height: 24),

            // 4. Direct Social Quick Channels (Telegram, WhatsApp, Email)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _buildSocialSupportItem(Icons.send, "Telegram", Colors.lightBlue),
                const SizedBox(width: 28),
                _buildSocialSupportItem(Icons.chat, "WhatsApp", Colors.green),
                const SizedBox(width: 28),
                _buildSocialSupportItem(
                    Icons.email_outlined, "Email", Colors.deepOrangeAccent),
              ],
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildFaqItem(String question, String answer) {
    return ListTile(
      dense: true,
      title: Text(
        question,
        style: const TextStyle(
            fontSize: 12.5, color: primaryBrown, fontWeight: FontWeight.w600),
      ),
      trailing:
          const Icon(Icons.arrow_forward_ios, size: 12, color: Colors.black38),
      onTap: () => _showFaqDetail(question, answer),
    );
  }

  Widget _buildSocialSupportItem(IconData icon, String name, Color color) {
    return GestureDetector(
      onTap: () => _launchSocialSupport(name),
      child: Column(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(height: 6),
          Text(
            name,
            style: const TextStyle(
                fontSize: 11,
                color: Colors.black54,
                fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}
