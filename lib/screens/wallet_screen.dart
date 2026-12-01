import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

class WalletScreen extends StatefulWidget {
  final int currentCoins;
  final Function(int) onCoinsRecharged;
  final String userUid;
  final int userNumericId;
  final int initialTab; // 0 = Recharge (Coins), 1 = Points

  const WalletScreen({
    super.key,
    required this.currentCoins,
    required this.onCoinsRecharged,
    required this.userUid,
    required this.userNumericId,
    this.initialTab = 0,
  });

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  late int _activeTab; // 0 = Recharge, 1 = Points
  int _pointsSubTab = 0; // 0 = Cash out, 1 = Exchange, 2 = Transfer

  late int _coins;
  double _points = 0.0;
  double _frozenPoints = 0.0;
  int _todayPoints = 0;
  bool _hideFrozenPoints = true;
  bool _isAgentOrSeller = false;

  // Recharge state
  int _selectedPackageIdx = 0;
  int _selectedPayMethod = 0; // 0 = Binance Pay, 1 = USDT (TRC20)
  String _selectedCountry = "All country";
  late TextEditingController _userIdController;
  bool _isProcessingPayment = false;
  StreamSubscription? _walletSub;

  // Cash out state (matching AXRecorder_20261201_01.mp4)
  String _selectedCurrencyCode = "ETB";
  String _selectedCurrencyName = "Ethiopia";
  String _selectedCurrencyFlag = "🇪🇹";
  double _currencyPerUsd = 180.0; // 180 ETB = 1$ = 10000 Points
  String _selectedCashoutMethod = "CBE";
  final TextEditingController _cashoutPointsCtrl = TextEditingController();
  final TextEditingController _cashoutAccountCtrl = TextEditingController();
  final TextEditingController _cashoutHolderNameCtrl = TextEditingController();

  // Exchange state
  final TextEditingController _exchangePointsCtrl = TextEditingController();

  // Transfer points state
  final TextEditingController _transferTargetIdCtrl = TextEditingController();
  final TextEditingController _transferPointsCtrl = TextEditingController();
  String _transferReceiverName = "";

  final String _serverUrl = "https://nile-token-server.onrender.com";

  static const Color kPageBg = Color(0xFFF6F7F9);
  static const Color kCardWhite = Color(0xFFFFFFFF);
  static const Color kInputFill = Color(0xFFEDEEF2);
  static const Color kTextDark = Color(0xFF1F2329);
  static const Color kTextMuted = Color(0xFF7A818E);
  static const Color kTealAccent = Color(0xFF00BFA5);
  static const Color kTealDark = Color(0xFF00897B);
  static const Color kPriceCoral = Color(0xFFE85A3C);
  static const Color kGoldCoin = Color(0xFFF3BA2F);

  static const List<Map<String, dynamic>> _binancePackages = [
    {"coins": 35000, "label": "35,000", "price": "\$5", "usd": 5, "bonus": "+0%"},
    {"coins": 70000, "label": "70,000", "price": "\$10", "usd": 10, "bonus": "+5%"},
    {"coins": 210000, "label": "210,000", "price": "\$30", "usd": 30, "bonus": "+8%"},
    {"coins": 350000, "label": "350,000", "price": "\$50", "usd": 50, "bonus": "+10%"},
    {"coins": 700000, "label": "700,000", "price": "\$100", "usd": 100, "bonus": "+15%"},
    {"coins": 3500000, "label": "3,500,000", "price": "\$500", "usd": 500, "bonus": "+25%"},
  ];

  static const List<Map<String, dynamic>> _currencyList = [
    {"code": "USDT", "name": "USDT", "flag": "₮", "ratePerUsd": 1.0},
    {"code": "Epay-USD", "name": "Epay-USD", "flag": "💵", "ratePerUsd": 1.0},
    {"code": "BINANCE-USDT", "name": "BINANCE-USDT", "flag": "🟡", "ratePerUsd": 1.0},
    {"code": "ETB", "name": "Ethiopia", "flag": "🇪🇹", "ratePerUsd": 180.0},
    {"code": "PHP", "name": "Philippines", "flag": "🇵🇭", "ratePerUsd": 56.0},
    {"code": "MMK", "name": "Burma", "flag": "🇲🇲", "ratePerUsd": 2100.0},
    {"code": "NGN", "name": "Nigeria", "flag": "🇳🇬", "ratePerUsd": 1550.0},
    {"code": "NPR", "name": "Nepal", "flag": "🇳🇵", "ratePerUsd": 134.0},
    {"code": "INR", "name": "India", "flag": "🇮🇳", "ratePerUsd": 84.0},
    {"code": "DZD", "name": "Algeria", "flag": "🇩🇿", "ratePerUsd": 135.0},
    {"code": "XOF", "name": "Togo", "flag": "🇹🇬", "ratePerUsd": 610.0},
    {"code": "BDT", "name": "Bangladesh", "flag": "🇧🇩", "ratePerUsd": 119.0},
    {"code": "BRL", "name": "Brazil", "flag": "🇧🇷", "ratePerUsd": 5.7},
    {"code": "GHS", "name": "Ghana", "flag": "🇬🇭", "ratePerUsd": 15.5},
    {"code": "IDR", "name": "Indonesia", "flag": "🇮🇩", "ratePerUsd": 15800.0},
    {"code": "QR", "name": "Qatar", "flag": "🇶🇦", "ratePerUsd": 3.64},
    {"code": "SAR", "name": "Saudi Arabia", "flag": "🇸🇦", "ratePerUsd": 3.75},
    {"code": "USD", "name": "USA", "flag": "🇺🇸", "ratePerUsd": 1.0},
    {"code": "UGX", "name": "Uganda", "flag": "🇺🇬", "ratePerUsd": 3700.0},
    {"code": "AED", "name": "United Arab Emirates", "flag": "🇦🇪", "ratePerUsd": 3.67},
  ];

  static const List<Map<String, dynamic>> _ethiopiaPaymentMethods = [
    {"name": "CBE", "tag": "ETB Br", "fee": "3%", "icon": Icons.account_balance, "color": Color(0xFF6D28D9)},
    {"name": "Telebirr", "tag": "ETB Br", "fee": "3%", "icon": Icons.phone_android, "color": Color(0xFF0284C7)},
    {"name": "Awash Bank", "tag": "ETB Br", "fee": "3%", "icon": Icons.account_balance_wallet, "color": Color(0xFFEA580C)},
    {"name": "Abyssinia Bank", "tag": "ETB Br", "fee": "3%", "icon": Icons.stars_rounded, "color": Color(0xFFD97706)},
    {"name": "Cooperative Bank of Oromia", "tag": "ETB Br", "fee": "3%", "icon": Icons.business_rounded, "color": Color(0xFF0EA5E9)},
    {"name": "Dashen Bank", "tag": "ETB Br", "fee": "3%", "icon": Icons.shield_rounded, "color": Color(0xFF1D4ED8)},
  ];

  static const List<Map<String, dynamic>> _globalPaymentMethods = [
    {"name": "Binance Pay ID", "tag": "USDT", "fee": "0%", "icon": Icons.currency_bitcoin, "color": Color(0xFFF3BA2F)},
    {"name": "USDT (TRC20)", "tag": "USDT", "fee": "1%", "icon": Icons.account_balance_wallet, "color": Color(0xFF26A17B)},
    {"name": "Epay Global", "tag": "USD", "fee": "2%", "icon": Icons.payments_rounded, "color": Color(0xFF00BFA5)},
  ];

  static const List<Map<String, int>> _exchangeOptions = [
    {"points": 10000, "coins": 8000},
    {"points": 50000, "coins": 40000},
    {"points": 100000, "coins": 80000},
    {"points": 500000, "coins": 400000},
  ];

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab;
    _coins = widget.currentCoins;
    _userIdController =
        TextEditingController(text: widget.userNumericId.toString());
    _cashoutPointsCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    _exchangePointsCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    _listenToUserWallet();
  }

  @override
  void dispose() {
    _walletSub?.cancel();
    _userIdController.dispose();
    _cashoutPointsCtrl.dispose();
    _cashoutAccountCtrl.dispose();
    _cashoutHolderNameCtrl.dispose();
    _exchangePointsCtrl.dispose();
    _transferTargetIdCtrl.dispose();
    _transferPointsCtrl.dispose();
    super.dispose();
  }

  void _listenToUserWallet() {
    _walletSub = FirebaseFirestore.instance
        .collection('users')
        .doc(widget.userUid)
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;
      if (!snapshot.exists) return;
      final data = snapshot.data();
      if (data == null) return;

      final String role = (data['role'] ?? '').toString().toLowerCase();
      final bool isAg = data['isAgent'] == true ||
          data['isCoinSeller'] == true ||
          role == 'agent' ||
          role == 'coinseller' ||
          (data['agencyId'] ?? '').toString().isNotEmpty;

      setState(() {
        _coins = (data['coins'] as num?)?.toInt() ?? _coins;
        _points = (data['points'] as num?)?.toDouble() ?? 0.0;
        _frozenPoints = (data['frozenPoints'] as num?)?.toDouble() ?? 0.0;
        _todayPoints = (data['todayPoints'] as num?)?.toInt() ?? 0;
        _isAgentOrSeller = isAg;
      });
    });
  }

  String _formatPointsDisplay(double val) {
    if (val == val.roundToDouble()) {
      return val.toInt().toString();
    }
    return val.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  // ===========================================================================
  // RECHARGE FLOW (BINANCE PAY / USDT)
  // ===========================================================================
  Future<void> _recordVerifiedTransaction({
    required int addedCoins,
    required String amountStr,
    required String orderRef,
    required int targetNumericId,
    required bool serverAlreadyCredited,
  }) async {
    final db = FirebaseFirestore.instance;
    final txnRef = db.collection('recharge_transactions').doc(orderRef);
    final existing = await txnRef.get();
    if (existing.exists) return;

    final batch = db.batch();

    if (!serverAlreadyCredited) {
      final userRef = db.collection('users').doc(widget.userUid);
      batch.set(
        userRef,
        {
          'coins': FieldValue.increment(addedCoins),
          'lastRechargeAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    }

    batch.set(txnRef, {
      'txnId': orderRef,
      'orderRef': orderRef,
      'userUid': widget.userUid,
      'userNumericId': widget.userNumericId,
      'targetNumericId': targetNumericId,
      'coins': addedCoins,
      'amount': amountStr,
      'method': "Binance Pay (USDT)",
      'status': 'VERIFIED_SUCCESS',
      'createdAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
    if (!serverAlreadyCredited) {
      widget.onCoinsRecharged(_coins + addedCoins);
    }
  }

  void _processBinancePay() {
    final pkg = _binancePackages[_selectedPackageIdx];
    final int coinsToAdd = pkg["coins"] as int;
    final String priceStr = pkg["price"] as String;
    final int usdAmount = pkg["usd"] as int;
    final String targetText = _userIdController.text.trim();
    final int? targetNumericId = int.tryParse(targetText);

    if (targetNumericId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.redAccent,
          content: Text("Please enter a valid numeric User ID!"),
        ),
      );
      return;
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCardWhite,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: kTealAccent, width: 1.4),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: const BoxDecoration(
                color: kGoldCoin,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.currency_bitcoin,
                  color: Colors.black, size: 22),
            ),
            const SizedBox(width: 10),
            const Text(
              "Binance Pay",
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                  color: kTextDark),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Recharge Account: ID $targetNumericId",
                style: const TextStyle(color: kTextMuted, fontSize: 13)),
            const SizedBox(height: 10),
            Text("Package: 🪙 $coinsToAdd Coins",
                style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: kTextDark)),
            const SizedBox(height: 4),
            Text("Price: $priceStr (USDT)",
                style: const TextStyle(
                    color: kPriceCoral,
                    fontWeight: FontWeight.bold,
                    fontSize: 18)),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: kPageBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.black12),
              ),
              child: const Row(
                children: [
                  Icon(Icons.verified_user, size: 16, color: kTealAccent),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      "Secured by Binance Pay server verification. Coins are credited after payment confirmation.",
                      style: TextStyle(fontSize: 11, color: kTextMuted),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Cancel", style: TextStyle(color: kTextMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: kTealAccent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              await _initiateServerBinanceOrder(
                coinsToAdd: coinsToAdd,
                priceStr: priceStr,
                usdAmount: usdAmount,
                targetNumericId: targetNumericId,
              );
            },
            child: const Text("Proceed to Pay",
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Future<void> _initiateServerBinanceOrder({
    required int coinsToAdd,
    required String priceStr,
    required int usdAmount,
    required int targetNumericId,
  }) async {
    setState(() => _isProcessingPayment = true);

    final String effectiveUid =
        targetNumericId == widget.userNumericId ? widget.userUid : "";

    try {
      final response = await http
          .post(
            Uri.parse("$_serverUrl/api/create-order"),
            headers: {"Content-Type": "application/json"},
            body: jsonEncode({
              "uid": effectiveUid,
              "userUid": effectiveUid,
              "numericId": targetNumericId,
              "userNumericId": widget.userNumericId,
              "targetNumericId": targetNumericId,
              "coins": coinsToAdd,
              "usdAmount": usdAmount,
              "amount": usdAmount,
              "priceUsd": usdAmount,
            }),
          )
          .timeout(const Duration(seconds: 45));

      if (response.statusCode != 200) {
        throw Exception("Server returned status ${response.statusCode}");
      }

      final raw = jsonDecode(response.body);
      final Map res = raw is Map ? raw : {};

      final bool isSuccess = res['success'] == true;
      final String status = (res['status'] ?? '').toString().toUpperCase();
      final bool isVerified = res['verified'] == true;
      final String serverOrderRef = (res['orderRef'] ?? '').toString();

      if (isSuccess && isVerified && serverOrderRef.isNotEmpty) {
        await _recordVerifiedTransaction(
          addedCoins: coinsToAdd,
          amountStr: priceStr,
          orderRef: serverOrderRef,
          targetNumericId: targetNumericId,
          serverAlreadyCredited: true,
        );

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: kTealAccent,
              content: Text(
                "Payment verified! 🪙 $coinsToAdd Coins credited.",
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold),
              ),
            ),
          );
        }
        return;
      }

      if (isSuccess && status == 'PENDING' && serverOrderRef.isNotEmpty) {
        final String checkoutUrl = (res['checkoutUrl'] ?? '').toString();
        final String payId =
            (res['binancePayId'] ?? '1059643208').toString();
        if (mounted) {
          _showPendingVerificationDialog(
            orderRef: serverOrderRef,
            coinsToAdd: coinsToAdd,
            priceStr: priceStr,
            targetNumericId: targetNumericId,
            checkoutUrl: checkoutUrl,
            binancePayId: payId,
          );
        }
        return;
      }

      final String errMsg =
          (res['error'] ?? res['message'] ?? 'Order creation failed').toString();
      throw Exception(errMsg);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.redAccent,
            duration: const Duration(seconds: 4),
            content: Text(
              "Order could not be created. Check internet connection and try again. ($e)",
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessingPayment = false);
    }
  }

  void _showPendingVerificationDialog({
    required String orderRef,
    required int coinsToAdd,
    required String priceStr,
    required int targetNumericId,
    required String checkoutUrl,
    required String binancePayId,
  }) {
    String paymentTarget = binancePayId;
    if (checkoutUrl.isNotEmpty) {
      paymentTarget = checkoutUrl;
    }

    final TextEditingController txIdCtrl = TextEditingController();
    final ImagePicker picker = ImagePicker();
    String screenshotBase64 = "";
    String screenshotName = "";
    bool isSubmittingProof = false;
    bool proofSent = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: kCardWhite,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: kTealAccent, width: 1.4),
          ),
          title: Row(
            children: [
              const Expanded(
                child: Text(
                  "Complete Binance Payment",
                  style: TextStyle(
                      color: kTextDark,
                      fontWeight: FontWeight.bold,
                      fontSize: 16.5),
                ),
              ),
              if (proofSent)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE6FFFA),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    "Sent",
                    style: TextStyle(
                        color: kTealAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.bold),
                  ),
                ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Send exact $priceStr USDT for 🪙 $coinsToAdd Coins.",
                  style: const TextStyle(color: kTextMuted, fontSize: 13),
                ),
                const SizedBox(height: 6),
                Text(
                  "Order Ref: $orderRef",
                  style: const TextStyle(
                      color: kTealAccent,
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold),
                ),
                if (paymentTarget.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: kPageBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.black12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _selectedPayMethod == 1
                                    ? "USDT (TRC20) / Binance Pay ID:"
                                    : "Binance Pay ID:",
                                style: const TextStyle(
                                    color: kTextMuted, fontSize: 10),
                              ),
                              Text(
                                paymentTarget,
                                style: const TextStyle(
                                    color: kTextDark,
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.copy,
                              color: kTealAccent, size: 18),
                          onPressed: () {
                            Clipboard.setData(
                                ClipboardData(text: paymentTarget));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text("Copied to clipboard!")),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                const Text(
                  "Submit Payment Proof to Dashboard",
                  style: TextStyle(
                      color: kTextDark,
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: txIdCtrl,
                  style: const TextStyle(color: kTextDark, fontSize: 12.5),
                  decoration: InputDecoration(
                    hintText: "Enter Binance Order ID / TxID",
                    hintStyle:
                        const TextStyle(color: kTextMuted, fontSize: 11.5),
                    filled: true,
                    fillColor: kPageBg,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: () async {
                    try {
                      final XFile? picked = await picker.pickImage(
                        source: ImageSource.gallery,
                        maxWidth: 900,
                        maxHeight: 900,
                        imageQuality: 72,
                      );
                      if (picked == null) return;
                      final Uint8List bytes = await picked.readAsBytes();
                      if (bytes.length > 850000) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text(
                                    "Image too large. Pick a smaller screenshot.")),
                          );
                        }
                        return;
                      }
                      setDlgState(() {
                        screenshotBase64 =
                            "data:image/jpeg;base64,${base64Encode(bytes)}";
                        screenshotName = picked.name;
                      });
                    } catch (_) {}
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 10),
                    decoration: BoxDecoration(
                      color: kPageBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: screenshotBase64.isNotEmpty
                            ? kTealAccent
                            : Colors.black12,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          screenshotBase64.isNotEmpty
                              ? Icons.check_circle
                              : Icons.add_photo_alternate_outlined,
                          color: kTealAccent,
                          size: 19,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            screenshotBase64.isNotEmpty
                                ? "Screenshot: $screenshotName"
                                : "Upload Payment Screenshot",
                            style: TextStyle(
                              color: screenshotBase64.isNotEmpty
                                  ? kTealAccent
                                  : kTextDark,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 38,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kTextDark,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: isSubmittingProof
                        ? null
                        : () async {
                            final String tx = txIdCtrl.text.trim();
                            if (tx.isEmpty && screenshotBase64.isEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  backgroundColor: Colors.redAccent,
                                  content: Text(
                                      "Enter TxID or upload payment screenshot first."),
                                ),
                              );
                              return;
                            }
                            setDlgState(() => isSubmittingProof = true);
                            try {
                              final db = FirebaseFirestore.instance;
                              final String refUsed =
                                  tx.isNotEmpty ? tx : orderRef;
                              final Map<String, dynamic> proofPayload = {
                                'orderRef': orderRef,
                                'orderId': orderRef,
                                'uid': widget.userUid,
                                'userUid': widget.userUid,
                                'userNumericId': widget.userNumericId,
                                'targetNumericId': targetNumericId,
                                'numericId': targetNumericId,
                                'coins': coinsToAdd,
                                'amount': priceStr,
                                'usdAmount': int.tryParse(priceStr
                                        .replaceAll(RegExp(r'[^0-9]'), '')) ??
                                    0,
                                'paymentMethod': _selectedPayMethod == 1
                                    ? 'USDT (TRC20)'
                                    : 'Binance Pay (USDT)',
                                'binanceTxId': refUsed,
                                'transactionId': refUsed,
                                'proofScreenshot': screenshotBase64,
                                'screenshotUrl': screenshotBase64,
                                'status': 'PROOF_SUBMITTED',
                                'credited': false,
                                'proofSubmittedAt':
                                    FieldValue.serverTimestamp(),
                                'timestamp': FieldValue.serverTimestamp(),
                              };

                              final batch = db.batch();
                              batch.set(
                                  db
                                      .collection('binance_orders')
                                      .doc(orderRef),
                                  proofPayload,
                                  SetOptions(merge: true));
                              batch.set(
                                  db
                                      .collection('recharge_requests')
                                      .doc(orderRef),
                                  proofPayload,
                                  SetOptions(merge: true));
                              await batch.commit();

                              setDlgState(() {
                                isSubmittingProof = false;
                                proofSent = true;
                              });
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    backgroundColor: kTealAccent,
                                    content: Text(
                                      "Proof sent to Admin Dashboard!",
                                      style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                );
                              }
                            } catch (e) {
                              setDlgState(() => isSubmittingProof = false);
                            }
                          },
                    icon: const Icon(Icons.send_rounded, size: 15),
                    label: Text(
                      proofSent
                          ? "Update Proof on Dashboard"
                          : "Send Proof to Dashboard",
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("Close", style: TextStyle(color: kTextMuted)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: kTealAccent,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                Navigator.pop(ctx);
                await _verifyPendingBinanceOrder(
                  orderRef: orderRef,
                  coinsToAdd: coinsToAdd,
                  priceStr: priceStr,
                  targetNumericId: targetNumericId,
                );
              },
              child: const Text(
                "Verify Payment",
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _verifyPendingBinanceOrder({
    required String orderRef,
    required int coinsToAdd,
    required String priceStr,
    required int targetNumericId,
  }) async {
    setState(() => _isProcessingPayment = true);
    try {
      final response = await http
          .post(
            Uri.parse("$_serverUrl/api/verify-payment"),
            headers: {"Content-Type": "application/json"},
            body: jsonEncode({
              "orderRef": orderRef,
              "txnId": orderRef,
              "userUid": widget.userUid,
              "targetNumericId": targetNumericId,
              "coins": coinsToAdd,
            }),
          )
          .timeout(const Duration(seconds: 30));

      final raw = jsonDecode(response.body);
      final Map res = raw is Map ? raw : {};

      if (response.statusCode == 200 && res['verified'] == true) {
        await _recordVerifiedTransaction(
          addedCoins: coinsToAdd,
          amountStr: priceStr,
          orderRef: orderRef,
          targetNumericId: targetNumericId,
          serverAlreadyCredited: true,
        );

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: kTealAccent,
              content: Text(
                "Payment approved! 🪙 $coinsToAdd Coins added to your wallet.",
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold),
              ),
            ),
          );
        }
      } else {
        final String msg = (res['message'] ??
                'Payment is still pending admin approval. Please wait and check again.')
            .toString();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Colors.orangeAccent,
              content: Text(
                msg,
                style: const TextStyle(
                    color: Colors.black, fontWeight: FontWeight.bold),
              ),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.redAccent,
            content: Text("Verification error: $e"),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessingPayment = false);
    }
  }

  // ===========================================================================
  // POINTS TAB ACTIONS (CASH OUT, EXCHANGE, TRANSFER)
  // ===========================================================================
  void _openCurrencySelectorSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          height: MediaQuery.of(context).size.height * 0.72,
          decoration: const BoxDecoration(
            color: kCardWhite,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const SizedBox(width: 24),
                    const Text(
                      "Currency Type",
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.bold,
                        color: kTextDark,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: kTextMuted),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFECEEF2)),
              Expanded(
                child: ListView.separated(
                  itemCount: _currencyList.length,
                  separatorBuilder: (_, __) =>
                      const Divider(height: 1, indent: 60, color: Color(0xFFF2F4F7)),
                  itemBuilder: (context, index) {
                    final item = _currencyList[index];
                    final String code = item['code'].toString();
                    final String name = item['name'].toString();
                    final String flag = item['flag'].toString();
                    final double rate = (item['ratePerUsd'] as num).toDouble();
                    final bool isSelected = _selectedCurrencyCode == code;

                    return ListTile(
                      leading: CircleAvatar(
                        radius: 17,
                        backgroundColor: const Color(0xFFF3F4F6),
                        child: Text(flag, style: const TextStyle(fontSize: 18)),
                      ),
                      title: Row(
                        children: [
                          Text(
                            name,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: kTextDark,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF3F4F6),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              code,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: kTextMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      trailing: isSelected
                          ? const Icon(Icons.check_circle,
                              color: kTealAccent, size: 20)
                          : null,
                      onTap: () {
                        setState(() {
                          _selectedCurrencyCode = code;
                          _selectedCurrencyName = name;
                          _selectedCurrencyFlag = flag;
                          _currencyPerUsd = rate;
                          if (code == "ETB") {
                            _selectedCashoutMethod = "CBE";
                          } else {
                            _selectedCashoutMethod = "Binance Pay ID";
                          }
                        });
                        Navigator.pop(ctx);
                      },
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

  void _openPaymentMethodSelectorSheet() {
    final List<Map<String, dynamic>> methods = _selectedCurrencyCode == "ETB"
        ? _ethiopiaPaymentMethods
        : _globalPaymentMethods;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          height: MediaQuery.of(context).size.height * 0.65,
          decoration: const BoxDecoration(
            color: kCardWhite,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const SizedBox(width: 24),
                    const Text(
                      "Payment method",
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.bold,
                        color: kTextDark,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: kTextMuted),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              Container(
                width: double.infinity,
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF7ED),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Recommended Method",
                      style: TextStyle(
                        color: Color(0xFFEA580C),
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      "Lower fees and reviewed within 24 hours",
                      style: TextStyle(
                        color: Color(0xFF9A3412),
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  itemCount: methods.length,
                  itemBuilder: (context, index) {
                    final m = methods[index];
                    final String mName = m['name'].toString();
                    final String tag = m['tag'].toString();
                    final String fee = m['fee'].toString();
                    final IconData iconData = m['icon'] as IconData;
                    final Color iconColor = m['color'] as Color;
                    final bool isSelected = _selectedCashoutMethod == mName;

                    return GestureDetector(
                      onTap: () {
                        setState(() {
                          _selectedCashoutMethod = mName;
                        });
                        Navigator.pop(ctx);
                      },
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9FAFB),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isSelected
                                ? kTealAccent
                                : const Color(0xFFE5E7EB),
                            width: isSelected ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          mName,
                                          style: const TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.bold,
                                            color: kTextDark,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(
                                              color: const Color(0xFFE5E7EB)),
                                        ),
                                        child: Text(
                                          tag,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: kTextMuted,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    "Fee:$fee",
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: kTextMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            CircleAvatar(
                              radius: 16,
                              backgroundColor: iconColor.withOpacity(0.12),
                              child: Icon(iconData, color: iconColor, size: 18),
                            ),
                            const SizedBox(width: 8),
                            const Icon(Icons.chevron_right,
                                color: kTextMuted, size: 20),
                          ],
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

  Future<void> _submitCashoutRequest() async {
    final int reqPoints = int.tryParse(_cashoutPointsCtrl.text.trim()) ?? 0;

    if (reqPoints < 100000 || reqPoints % 100000 != 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.redAccent,
          content: Text("Please enter a multiple of 100,000 Points!"),
        ),
      );
      return;
    }

    if (_points < reqPoints) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.redAccent,
          content: Text("Insufficient Points Balance!"),
        ),
      );
      return;
    }

    final String account = _cashoutAccountCtrl.text.trim();
    final String holderName = _cashoutHolderNameCtrl.text.trim();

    if (account.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.redAccent,
          content: Text("Please enter your Bank Account / Phone / Wallet ID!"),
        ),
      );
      return;
    }

    setState(() => _isProcessingPayment = true);
    try {
      final db = FirebaseFirestore.instance;
      final userRef = db.collection('users').doc(widget.userUid);
      final double usdAmount = reqPoints / 10000.0;
      final double feeFactor = _selectedCurrencyCode == "ETB" ? 0.97 : 1.0;
      final double netLocalAmount = usdAmount * _currencyPerUsd * feeFactor;
      String resolvedUserName = "ID ${widget.userNumericId}";

      await db.runTransaction((tx) async {
        final snap = await tx.get(userRef);
        final data = snap.data();
        final double curPts = (data?['points'] as num?)?.toDouble() ?? 0.0;
        if (curPts < reqPoints) {
          throw Exception("Insufficient points balance");
        }
        final String rawName = (data?['name'] ?? '').toString().trim();
        if (rawName.isNotEmpty) {
          resolvedUserName = holderName.isNotEmpty
              ? "$holderName ($rawName - ${widget.userNumericId})"
              : "$rawName (${widget.userNumericId})";
        } else if (holderName.isNotEmpty) {
          resolvedUserName = "$holderName (${widget.userNumericId})";
        }

        tx.update(userRef, {
          'points': FieldValue.increment(-reqPoints),
        });
      });

      await db.collection('withdraw_requests').add({
        'userUid': widget.userUid,
        'userName': resolvedUserName,
        'userNumericId': widget.userNumericId,
        'points': reqPoints,
        'usdAmount': usdAmount,
        'currencyCode': _selectedCurrencyCode,
        'localAmount': double.parse(netLocalAmount.toStringAsFixed(2)),
        'method': "$_selectedCashoutMethod ($_selectedCurrencyCode)",
        'account': account,
        'holderName': holderName,
        'status': 'PENDING',
        'createdAt': FieldValue.serverTimestamp(),
      });

      _cashoutPointsCtrl.clear();
      _cashoutAccountCtrl.clear();
      _cashoutHolderNameCtrl.clear();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: kTealAccent,
            content: Text(
              "Withdrawal request submitted! Reviewed within 24 hours.",
              style:
                  TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Withdrawal failed: $e")),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessingPayment = false);
    }
  }

  Future<void> _executeExchangePoints() async {
    final int ptsCost = int.tryParse(_exchangePointsCtrl.text.trim()) ?? 0;
    if (ptsCost < 10000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.redAccent,
          content: Text("Minimum exchange is 10,000 Points."),
        ),
      );
      return;
    }
    if (_points < ptsCost) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.redAccent,
          content: Text("Insufficient Points Balance."),
        ),
      );
      return;
    }

    // Agents / Coin Sellers get 96% to sellerCoins; regular users get 80% to coins
    final double rate = _isAgentOrSeller ? 0.96 : 0.80;
    final int coinsGain = (ptsCost * rate).floor();

    setState(() => _isProcessingPayment = true);
    try {
      final db = FirebaseFirestore.instance;
      final userRef = db.collection('users').doc(widget.userUid);

      await db.runTransaction((tx) async {
        final snap = await tx.get(userRef);
        final data = snap.data() ?? {};
        final double curPts = (data['points'] as num?)?.toDouble() ?? 0.0;
        if (curPts < ptsCost) {
          throw Exception("Insufficient points");
        }

        if (_isAgentOrSeller) {
          tx.update(userRef, {
            'points': FieldValue.increment(-ptsCost),
            'sellerCoins': FieldValue.increment(coinsGain),
          });
        } else {
          tx.update(userRef, {
            'points': FieldValue.increment(-ptsCost),
            'coins': FieldValue.increment(coinsGain),
          });
        }
      });

      await db.collection('point_transactions').add({
        'userUid': widget.userUid,
        'userNumericId': widget.userNumericId,
        'type': _isAgentOrSeller
            ? 'AGENT_EXCHANGE_TO_SELLER_COINS'
            : 'EXCHANGE_TO_COINS',
        'points': -ptsCost,
        'coinsAdded': coinsGain,
        'createdAt': FieldValue.serverTimestamp(),
      });

      if (!_isAgentOrSeller) {
        widget.onCoinsRecharged(_coins + coinsGain);
      }

      _exchangePointsCtrl.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: kTealAccent,
            content: Text(
              _isAgentOrSeller
                  ? "Exchanged $ptsCost Points → +$coinsGain Coins added to Coin Seller Balance!"
                  : "Exchanged $ptsCost Points → +$coinsGain Coins added to Wallet!",
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Exchange error: $e")),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessingPayment = false);
    }
  }

  Future<void> _lookupTransferTarget() async {
    final String q = _transferTargetIdCtrl.text.trim();
    if (q.isEmpty) return;
    final int? numId = int.tryParse(q);
    if (numId == null) {
      setState(() => _transferReceiverName = "Enter numeric ID");
      return;
    }
    setState(() => _transferReceiverName = "Searching...");
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .where('numericId', isEqualTo: numId)
          .limit(1)
          .get();
      if (snap.docs.isNotEmpty) {
        final d = snap.docs.first.data();
        final String nm =
            (d['name'] ?? d['displayName'] ?? "User $numId").toString();
        setState(() => _transferReceiverName = nm);
      } else {
        setState(() => _transferReceiverName = "User not found");
      }
    } catch (_) {
      setState(() => _transferReceiverName = "Lookup failed");
    }
  }

  Future<void> _executeTransferPoints() async {
    final String targetStr = _transferTargetIdCtrl.text.trim();
    final int? targetNumId = int.tryParse(targetStr);
    final int ptsToSend = int.tryParse(_transferPointsCtrl.text.trim()) ?? 0;

    if (targetNumId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please enter a valid target User ID.")),
      );
      return;
    }
    if (targetNumId == widget.userNumericId) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Cannot transfer points to yourself.")),
      );
      return;
    }
    if (ptsToSend < 1000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Minimum transfer is 1,000 Points.")),
      );
      return;
    }
    if (_points < ptsToSend) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Insufficient Points Balance.")),
      );
      return;
    }

    setState(() => _isProcessingPayment = true);
    try {
      final db = FirebaseFirestore.instance;
      final qSnap = await db
          .collection('users')
          .where('numericId', isEqualTo: targetNumId)
          .limit(1)
          .get();
      if (qSnap.docs.isEmpty) {
        throw Exception("Target user ID $targetNumId not found");
      }

      final receiverRef = qSnap.docs.first.reference;
      final senderRef = db.collection('users').doc(widget.userUid);

      await db.runTransaction((tx) async {
        final sSnap = await tx.get(senderRef);
        final double curPts =
            (sSnap.data()?['points'] as num?)?.toDouble() ?? 0.0;
        if (curPts < ptsToSend) {
          throw Exception("Insufficient points");
        }
        tx.update(senderRef, {'points': FieldValue.increment(-ptsToSend)});
        tx.update(receiverRef, {'points': FieldValue.increment(ptsToSend)});
      });

      await db.collection('point_transactions').add({
        'userUid': widget.userUid,
        'userNumericId': widget.userNumericId,
        'targetNumericId': targetNumId,
        'type': 'POINTS_TRANSFER',
        'points': -ptsToSend,
        'createdAt': FieldValue.serverTimestamp(),
      });

      _transferTargetIdCtrl.clear();
      _transferPointsCtrl.clear();
      setState(() => _transferReceiverName = "");

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: kTealAccent,
            content: Text(
              "Transferred $ptsToSend Points to ID $targetNumId!",
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Transfer failed: $e")),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessingPayment = false);
    }
  }

  void _showPointsDetailsModal() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        height: MediaQuery.of(context).size.height * 0.72,
        decoration: const BoxDecoration(
          color: kCardWhite,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.black12,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              "Points & Withdrawal History",
              style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.bold,
                  color: kTextDark),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('point_transactions')
                    .where('userUid', isEqualTo: widget.userUid)
                    .limit(30)
                    .snapshots(),
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return const Center(
                        child: CircularProgressIndicator(color: kTealAccent));
                  }
                  final docs = snapshot.data!.docs;
                  if (docs.isEmpty) {
                    return const Center(
                      child: Text("No points records yet.",
                          style: TextStyle(color: kTextMuted)),
                    );
                  }
                  return ListView.separated(
                    itemCount: docs.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, color: Color(0xFFF2F4F7)),
                    itemBuilder: (context, idx) {
                      final d = docs[idx].data() as Map<String, dynamic>;
                      final int pts = (d['points'] as num?)?.toInt() ?? 0;
                      final String type = (d['type'] ?? 'POINTS').toString();
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          type.replaceAll('_', ' '),
                          style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: kTextDark),
                        ),
                        trailing: Text(
                          pts >= 0 ? "+$pts" : "$pts",
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                            color: pts >= 0 ? kTealAccent : kPriceCoral,
                          ),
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

  // ===========================================================================
  // MAIN BUILD
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kPageBg,
      appBar: AppBar(
        backgroundColor: kPageBg,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new,
              color: kTextDark, size: 18),
          onPressed: () => Navigator.pop(context, _coins),
        ),
        title: Text(
          _activeTab == 0 ? "Recharge" : "Points",
          style: const TextStyle(
              color: kTextDark, fontSize: 17.5, fontWeight: FontWeight.w700),
        ),
        centerTitle: true,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: GestureDetector(
                onTap: () {
                  setState(() {
                    _activeTab = _activeTab == 0 ? 1 : 0;
                  });
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: kCardWhite,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: kTealAccent, width: 1.1),
                  ),
                  child: Text(
                    _activeTab == 0
                        ? "💎 ${_formatPointsDisplay(_points)}"
                        : "🪙 $_coins",
                    style: const TextStyle(
                      color: kTextDark,
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          _activeTab == 0 ? _buildCoinsTab() : _buildPointsTab(),
          if (_isProcessingPayment)
            Container(
              color: Colors.black26,
              child: const Center(
                child: CircularProgressIndicator(color: kTealAccent),
              ),
            ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 0: RECHARGE (COINS)
  // ===========================================================================
  Widget _buildCoinsTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                "User ID",
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: kTextDark,
                ),
              ),
              Text(
                "Balance: 🪙 $_coins",
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: kTextMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: kInputFill,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _userIdController,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14.5,
                      color: kTextDark,
                    ),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: () {
                    FocusScope.of(context).unfocus();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        backgroundColor: kTealAccent,
                        content: Text(
                          "Target confirmed: ${_userIdController.text}",
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    );
                  },
                  child: const Text(
                    "Confirm",
                    style: TextStyle(
                      color: kTealAccent,
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            "Country/Region",
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: kTextDark,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: kInputFill,
              borderRadius: BorderRadius.circular(12),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _selectedCountry,
                isExpanded: true,
                icon: const Icon(Icons.arrow_drop_down,
                    color: kTextDark, size: 24),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: kTextDark,
                ),
                items: const [
                  DropdownMenuItem(
                      value: "All country", child: Text("All country")),
                  DropdownMenuItem(value: "Ethiopia", child: Text("Ethiopia")),
                  DropdownMenuItem(value: "Global", child: Text("Global")),
                ],
                onChanged: (val) {
                  if (val != null) {
                    setState(() => _selectedCountry = val);
                  }
                },
              ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: const Color(0xFFFBEFD4),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: const BoxDecoration(
                    color: Color(0xFFE5533D),
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: Text(
                      "%",
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    "Official Agency Recharge",
                    style: TextStyle(
                      color: Color(0xFF4A3B22),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Text(
                  "20% off >",
                  style: TextStyle(
                    color: Color(0xFFD97724),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            "Recharge",
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: kTextDark,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _selectedPayMethod = 0),
                  child: Container(
                    height: 52,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: kCardWhite,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _selectedPayMethod == 0
                            ? kTealAccent
                            : Colors.black12,
                        width: _selectedPayMethod == 0 ? 1.6 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: const BoxDecoration(
                            color: kGoldCoin,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.currency_bitcoin,
                              color: Colors.black, size: 18),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            "Binance Pay",
                            style: TextStyle(
                              color: kTextDark,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _selectedPayMethod = 1),
                  child: Container(
                    height: 52,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: kCardWhite,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _selectedPayMethod == 1
                            ? kTealAccent
                            : Colors.black12,
                        width: _selectedPayMethod == 1 ? 1.6 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: const BoxDecoration(
                            color: Color(0xFF26A17B),
                            shape: BoxShape.circle,
                          ),
                          child: const Center(
                            child: Text(
                              "₮",
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            "USDT",
                            style: TextStyle(
                              color: kTextDark,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _binancePackages.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.96,
            ),
            itemBuilder: (context, idx) {
              final pkg = _binancePackages[idx];
              final isSelected = _selectedPackageIdx == idx;

              return GestureDetector(
                onTap: () => setState(() => _selectedPackageIdx = idx),
                child: Container(
                  decoration: BoxDecoration(
                    color: kCardWhite,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected ? kTealAccent : Colors.transparent,
                      width: isSelected ? 1.8 : 1.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.03),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Stack(
                    children: [
                      Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 26,
                              height: 26,
                              decoration: const BoxDecoration(
                                color: Color(0xFFFFF3CD),
                                shape: BoxShape.circle,
                              ),
                              child: const Center(
                                child: Text("🪙",
                                    style: TextStyle(fontSize: 16)),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              "${pkg['label']}",
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: kTextDark,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              "${pkg['price']}",
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: kPriceCoral,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (pkg['bonus'] != "+0%")
                        Positioned(
                          top: 5,
                          right: 5,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFEFEA),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              "${pkg['bonus']}",
                              style: const TextStyle(
                                color: kPriceCoral,
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: kTealAccent,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24)),
              ),
              onPressed: _isProcessingPayment ? null : _processBinancePay,
              child: Text(
                "Recharge (${_binancePackages[_selectedPackageIdx]['price']} USDT)",
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 1: POINTS TAB (MATCHING AXRecorder_20261201_01.mp4)
  // ===========================================================================
  Widget _buildPointsTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Mint Teal Gradient Points Balance Banner
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF28C3B9), Color(0xFF53D6CC)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF28C3B9).withOpacity(0.25),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      "Points Balance",
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 4),
                    GestureDetector(
                      onTap: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                                "10,000 Points = \$1 USD. Minimum cash out is 100,000 Points."),
                          ),
                        );
                      },
                      child: const Icon(Icons.help_outline,
                          color: Colors.white70, size: 15),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: const Center(
                            child: Text(
                              "P",
                              style: TextStyle(
                                color: Color(0xFF28C3B9),
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          _formatPointsDisplay(_points),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ],
                    ),
                    GestureDetector(
                      onTap: _showPointsDetailsModal,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: const Text(
                          "Details",
                          style: TextStyle(
                            color: Color(0xFF28C3B9),
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                GestureDetector(
                  onTap: () {
                    setState(() {
                      _hideFrozenPoints = !_hideFrozenPoints;
                    });
                  },
                  child: Row(
                    children: [
                      Text(
                        _hideFrozenPoints
                            ? "Frozen Points: *"
                            : "Frozen Points: ${_formatPointsDisplay(_frozenPoints)}",
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        _hideFrozenPoints
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        color: Colors.white,
                        size: 16,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),

          // 2. Sub-Tabs: Cash out | Exchange | Transfer
          Row(
            children: [
              _buildPointsSubTab(0, "Cash out"),
              const SizedBox(width: 24),
              _buildPointsSubTab(1, "Exchange"),
              const SizedBox(width: 24),
              _buildPointsSubTab(2, "Transfer"),
            ],
          ),

          const SizedBox(height: 14),

          if (_pointsSubTab == 0) _buildCashOutSubView(),
          if (_pointsSubTab == 1) _buildExchangeSubView(),
          if (_pointsSubTab == 2) _buildTransferSubView(),

          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildPointsSubTab(int index, String label) {
    final bool isSelected = _pointsSubTab == index;
    return GestureDetector(
      onTap: () {
        setState(() {
          _pointsSubTab = index;
        });
      },
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 15,
              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
              color: isSelected ? kTextDark : kTextMuted,
            ),
          ),
          const SizedBox(height: 5),
          Container(
            width: 24,
            height: 3,
            decoration: BoxDecoration(
              color: isSelected ? kTealAccent : Colors.transparent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // SUB-VIEW 0: CASH OUT (Currency Type, Payment Method, Multiple of 100000)
  // ---------------------------------------------------------------------------
  Widget _buildCashOutSubView() {
    final int enteredPts = int.tryParse(_cashoutPointsCtrl.text.trim()) ?? 0;
    final double usdEq = enteredPts / 10000.0;
    final double localEq = usdEq * _currencyPerUsd;
    final String localDisplay = localEq == localEq.roundToDouble()
        ? localEq.toInt().toString()
        : localEq.toStringAsFixed(2);

    return Column(
      children: [
        // Currency Type Selector Card
        GestureDetector(
          onTap: _openCurrencySelectorSheet,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
            decoration: BoxDecoration(
              color: kCardWhite,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  "Currency Type",
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: kTextDark,
                  ),
                ),
                Row(
                  children: [
                    Text(_selectedCurrencyFlag,
                        style: const TextStyle(fontSize: 18)),
                    const SizedBox(width: 8),
                    Text(
                      _selectedCurrencyName,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: kTextDark,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.chevron_right,
                        color: kTextMuted, size: 20),
                  ],
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),

        // Payment Method Selector Card
        GestureDetector(
          onTap: _openPaymentMethodSelectorSheet,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
            decoration: BoxDecoration(
              color: kCardWhite,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  "Payment Method",
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: kTextDark,
                  ),
                ),
                Row(
                  children: [
                    Text(
                      _selectedCashoutMethod,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: kTealDark,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.chevron_right,
                        color: kTextMuted, size: 20),
                  ],
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),

        // Points Amount Input Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: kCardWhite,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "Points amount for cashing out.",
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: kTextDark,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: const BoxDecoration(
                      color: Color(0xFF28C3B9),
                      shape: BoxShape.circle,
                    ),
                    child: const Center(
                      child: Text(
                        "P",
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _cashoutPointsCtrl,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: kTextDark,
                      ),
                      decoration: const InputDecoration(
                        hintText: "Please enter the quantity.",
                        hintStyle: TextStyle(
                          color: Color(0xFFB0B7C3),
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () {
                      final int maxMultiple =
                          (_points ~/ 100000) * 100000;
                      _cashoutPointsCtrl.text =
                          maxMultiple > 0 ? maxMultiple.toString() : "";
                    },
                    child: const Text(
                      "All",
                      style: TextStyle(
                        color: Color(0xFF28C3B9),
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 18, color: Color(0xFFF1F3F6)),
              const Text(
                "Enter a multiple of 100000",
                style: TextStyle(
                  color: Color(0xFFE11D48),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    "$_selectedCurrencyCode:$localDisplay",
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: kTextDark,
                    ),
                  ),
                  Text(
                    "${_currencyPerUsd == _currencyPerUsd.roundToDouble() ? _currencyPerUsd.toInt() : _currencyPerUsd}$_selectedCurrencyCode = 1\$ = 10000Points",
                    style: const TextStyle(
                      fontSize: 12,
                      color: kTextMuted,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // Account / Phone / Holder Name Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: kCardWhite,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "$_selectedCashoutMethod Account / Phone",
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: kTextDark,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _cashoutAccountCtrl,
                style: const TextStyle(fontSize: 14, color: kTextDark),
                decoration: InputDecoration(
                  hintText: _selectedCashoutMethod == "Telebirr"
                      ? "e.g. 0911223344"
                      : "Enter account number or wallet ID",
                  hintStyle: const TextStyle(color: kTextMuted, fontSize: 13),
                  filled: true,
                  fillColor: kPageBg,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _cashoutHolderNameCtrl,
                style: const TextStyle(fontSize: 14, color: kTextDark),
                decoration: InputDecoration(
                  hintText: "Account Holder Full Name",
                  hintStyle: const TextStyle(color: kTextMuted, fontSize: 13),
                  filled: true,
                  fillColor: kPageBg,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 22),

        // Full-width Withdraw Button
        SizedBox(
          width: double.infinity,
          height: 50,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF28C3B9),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(25),
              ),
            ),
            onPressed: _isProcessingPayment ? null : _submitCashoutRequest,
            child: const Text(
              "Withdraw",
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),

        const SizedBox(height: 18),

        // Recent Withdrawal Requests
        StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('withdraw_requests')
              .where('userUid', isEqualTo: widget.userUid)
              .limit(10)
              .snapshots(),
          builder: (context, snapshot) {
            if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
              return const SizedBox.shrink();
            }
            final docs = snapshot.data!.docs;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "Withdrawal Records",
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: kTextDark),
                ),
                const SizedBox(height: 8),
                ...docs.map((doc) {
                  final d = doc.data() as Map<String, dynamic>;
                  final String method = (d['method'] ?? 'Payout').toString();
                  final int pts = (d['points'] as num?)?.toInt() ?? 0;
                  final String st =
                      (d['status'] ?? 'PENDING').toString().toUpperCase();
                  Color stCol = Colors.orange;
                  if (st == 'PAID' || st == 'APPROVED') stCol = kTealAccent;
                  if (st == 'REJECTED') stCol = Colors.redAccent;

                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: kCardWhite,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              method,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: kTextDark),
                            ),
                            Text(
                              "$pts Points",
                              style: const TextStyle(
                                  fontSize: 11.5, color: kTextMuted),
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: stCol.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            st,
                            style: TextStyle(
                                color: stCol,
                                fontSize: 11,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            );
          },
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // SUB-VIEW 1: EXCHANGE POINTS TO COINS
  // ---------------------------------------------------------------------------
  Widget _buildExchangeSubView() {
    final int enteredPts = int.tryParse(_exchangePointsCtrl.text.trim()) ?? 0;
    final double rate = _isAgentOrSeller ? 0.96 : 0.80;
    final int estimatedCoins = (enteredPts * rate).floor();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: kCardWhite,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    "Points to Exchange",
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: kTextDark),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE6FFFA),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _isAgentOrSeller
                          ? "Agent Rate: 96% → Coin Seller"
                          : "Standard Rate: 80% → Wallet",
                      style: const TextStyle(
                        color: kTealDark,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _exchangePointsCtrl,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: kTextDark),
                      decoration: const InputDecoration(
                        hintText: "Minimum 10,000 Points",
                        hintStyle: TextStyle(color: kTextMuted, fontSize: 13.5),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () {
                      final int wholePts = _points.floor();
                      _exchangePointsCtrl.text =
                          wholePts >= 10000 ? wholePts.toString() : "";
                    },
                    child: const Text(
                      "All",
                      style: TextStyle(
                        color: Color(0xFF28C3B9),
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 18, color: Color(0xFFF1F3F6)),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text("You will receive:",
                      style: TextStyle(color: kTextMuted, fontSize: 12.5)),
                  Text(
                    "🪙 $estimatedCoins Coins",
                    style: const TextStyle(
                      color: kPriceCoral,
                      fontWeight: FontWeight.bold,
                      fontSize: 14.5,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _exchangeOptions.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 2.3,
          ),
          itemBuilder: (context, idx) {
            final opt = _exchangeOptions[idx];
            final int pts = opt["points"]!;
            final int cns =
                _isAgentOrSeller ? (pts * 0.96).floor() : opt["coins"]!;
            return GestureDetector(
              onTap: () {
                _exchangePointsCtrl.text = pts.toString();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: kCardWhite,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      "🪙 $cns Coins",
                      style: const TextStyle(
                        color: kTextDark,
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      "$pts Points",
                      style: const TextStyle(
                        color: kTextMuted,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF28C3B9),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(25),
              ),
            ),
            onPressed: _isProcessingPayment ? null : _executeExchangePoints,
            child: const Text(
              "Exchange Now",
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // SUB-VIEW 2: TRANSFER POINTS TO ANOTHER USER
  // ---------------------------------------------------------------------------
  Widget _buildTransferSubView() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: kCardWhite,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "Recipient User ID",
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: kTextDark),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _transferTargetIdCtrl,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(fontSize: 14.5, color: kTextDark),
                      decoration: InputDecoration(
                        hintText: "Enter numeric ID (e.g. 100086)",
                        hintStyle:
                            const TextStyle(color: kTextMuted, fontSize: 13),
                        filled: true,
                        fillColor: kPageBg,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF28C3B9),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 13),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: _lookupTransferTarget,
                    child: const Text("Check",
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              if (_transferReceiverName.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  "Recipient: $_transferReceiverName",
                  style: const TextStyle(
                    color: kTealDark,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              const Text(
                "Points Amount",
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: kTextDark),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _transferPointsCtrl,
                keyboardType: TextInputType.number,
                style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: kTextDark),
                decoration: InputDecoration(
                  hintText: "Minimum 1,000 Points",
                  hintStyle: const TextStyle(color: kTextMuted, fontSize: 13),
                  filled: true,
                  fillColor: kPageBg,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF28C3B9),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(25),
              ),
            ),
            onPressed: _isProcessingPayment ? null : _executeTransferPoints,
            child: const Text(
              "Transfer Points",
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ],
    );
  }
}
