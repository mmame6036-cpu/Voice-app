const express = require('express');
const http = require('http');
const path = require('path');
const fs = require('fs');
const cors = require('cors');
const { Server } = require('socket.io');
const { RtcTokenBuilder, RtcRole } = require('agora-token');

const app = express();
app.use(cors());
app.use(express.json({ limit: '5mb' }));

const server = http.createServer(app);
const io = new Server(server, {
  cors: {
    origin: '*',
    methods: ['GET', 'POST']
  }
});

const APP_ID = process.env.AGORA_APP_ID || 'd00a25d96dfc44cc866cd8f41c496b36';
const APP_CERTIFICATE = process.env.AGORA_APP_CERTIFICATE || 'f612162b922c4dc4857cf5ab274c0108';

// Store pending payment orders in memory
const pendingOrders = new Map();

// 1. Health Check Endpoint
app.get('/ping', (req, res) => {
  res.status(200).send('pong');
});

// Serve Admin HTML if present on disk
app.get('/admin', (req, res) => {
  const candidates = [
    path.join(__dirname, 'public', 'admin.html'),
    path.join(__dirname, 'admin.html'),
    path.join(__dirname, 'nile_admin_dashboard.html')
  ];
  for (const p of candidates) {
    if (fs.existsSync(p)) {
      return res.sendFile(p);
    }
  }
  return res.status(404).send('Admin dashboard HTML not found on server.');
});

// 2. Agora RTC Token Generator (Publisher and Subscriber)
app.get('/rtcToken', (req, res) => {
  const channelName = req.query.channelName;
  const uid = parseInt(req.query.uid, 10);

  let roleType = RtcRole.SUBSCRIBER;
  if (req.query.role === 'publisher') {
    roleType = RtcRole.PUBLISHER;
  }

  if (!channelName) {
    return res.status(400).json({ error: 'channelName is required' });
  }

  if (isNaN(uid)) {
    return res.status(400).json({ error: 'numeric uid is required' });
  }

  const expirationTimeInSeconds = 86400; // 24 hours
  const currentTimestamp = Math.floor(Date.now() / 1000);
  const privilegeExpiredTs = currentTimestamp + expirationTimeInSeconds;

  try {
    const token = RtcTokenBuilder.buildTokenWithUid(
      APP_ID,
      APP_CERTIFICATE,
      channelName,
      uid,
      roleType,
      privilegeExpiredTs
    );
    return res.json({ token });
  } catch (err) {
    return res.status(500).json({ error: 'Failed to generate token' });
  }
});

// 3. Binance Pay Order Creation Endpoint
app.post('/api/payment/binance-pay', (req, res) => {
  const { userUid, userNumericId, targetNumericId, coins, priceUsd, txnId } = req.body;

  if (!txnId) {
    return res.status(400).json({ success: false, message: 'Missing transaction ID' });
  }
  if (!coins) {
    return res.status(400).json({ success: false, message: 'Missing coins amount' });
  }
  if (!priceUsd) {
    return res.status(400).json({ success: false, message: 'Missing USD price' });
  }

  pendingOrders.set(txnId, {
    userUid,
    userNumericId,
    targetNumericId,
    coins,
    priceUsd,
    status: 'PENDING',
    createdAt: Date.now()
  });

  const payId = process.env.BINANCE_PAY_ID || 'YOUR_BINANCE_PAY_ID';

  return res.status(200).json({
    success: true,
    status: 'PENDING',
    verified: false,
    binancePayId: payId,
    message: 'Awaiting USDT payment confirmation'
  });
});

// 4. Binance Pay Order Verification Endpoint
app.post('/api/payment/verify-binance-pay', (req, res) => {
  const { txnId } = req.body;
  const order = pendingOrders.get(txnId);

  if (!order) {
    return res.status(404).json({ verified: false, message: 'Order not found or expired' });
  }

  if (order.status === 'PAID') {
    return res.status(200).json({ verified: true, credited: false });
  }

  return res.status(200).json({
    verified: false,
    message: 'Payment not confirmed yet. Please wait 1 minute or contact support with Order Ref.'
  });
});

// 5. Real-Time Seat, Gift, and Chat Sync (Socket.io)
const roomStates = {};

io.on('connection', (socket) => {
  console.log('User connected: ' + socket.id);

  socket.on('join_room', (data) => {
    const roomId = data.roomId;
    const userName = data.userName;

    socket.join(roomId);
    socket.roomId = roomId;
    socket.userName = userName;

    if (!roomStates[roomId]) {
      roomStates[roomId] = {
        seats: Array(30).fill(null)
      };
    }

    socket.emit('room_state_sync', {
      seats: roomStates[roomId].seats
    });

    console.log(userName + ' joined room: ' + roomId);
  });

  socket.on('seat_action', (data) => {
    const { roomId, seatIndex, userName, isLeaving } = data;

    if (roomStates[roomId] && seatIndex >= 0 && seatIndex < 30) {
      if (isLeaving) {
        roomStates[roomId].seats[seatIndex] = null;
      } else {
        for (let i = 0; i < 30; i++) {
          if (roomStates[roomId].seats[i] === userName) {
            roomStates[roomId].seats[i] = null;
          }
        }
        roomStates[roomId].seats[seatIndex] = userName;
      }

      const updatedUser = isLeaving ? null : userName;

      io.to(roomId).emit('seat_state_updated', {
        seatIndex,
        userName: updatedUser,
        seats: roomStates[roomId].seats
      });
    }
  });

  socket.on('send_gift', (data) => {
    if (data.roomId) {
      io.to(data.roomId).emit('gift_broadcast', data);
    }
  });

  socket.on('send_chat', (data) => {
    if (data.roomId) {
      io.to(data.roomId).emit('chat_message_received', data);
    }
  });

  socket.on('disconnect', () => {
    const roomId = socket.roomId;
    const userName = socket.userName;

    if (roomId && userName && roomStates[roomId]) {
      for (let i = 0; i < 30; i++) {
        if (roomStates[roomId].seats[i] === userName) {
          roomStates[roomId].seats[i] = null;
          io.to(roomId).emit('seat_state_updated', {
            seatIndex: i,
            userName: null,
            seats: roomStates[roomId].seats
          });
        }
      }
    }
    console.log('User disconnected: ' + socket.id);
  });
});

// 6. Keep-Alive Self-Ping Engine (Every 10 minutes)
const SERVER_URL = 'https://nile-token-server.onrender.com/ping';
setInterval(() => {
  fetch(SERVER_URL)
    .then(() => console.log('Keep-alive ping sent successfully'))
    .catch((err) => console.log('Keep-alive ping failed: ' + err.message));
}, 600000);

// ============================================================================
// 7. CoinSeller Checkout + Super Admin Dashboard Endpoints (Firebase Firestore)
// ============================================================================
let firestoreDb = null;
let firestoreFieldValue = null;

try {
  const admin = require('firebase-admin');
  if (!admin.apps.length) {
    if (process.env.FIREBASE_SERVICE_ACCOUNT_JSON) {
      const sa = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT_JSON);
      admin.initializeApp({
        credential: admin.credential.cert(sa)
      });
    } else if (process.env.GOOGLE_APPLICATION_CREDENTIALS) {
      admin.initializeApp({
        credential: admin.credential.applicationDefault()
      });
    }
  }
  if (admin.apps.length) {
    firestoreDb = admin.firestore();
    firestoreFieldValue = admin.firestore.FieldValue;
  }
} catch (fbErr) {
  console.log('Firebase Admin optional init note: ' + fbErr.message);
}

function fmtTs(raw) {
  if (!raw) return '';
  if (typeof raw === 'string') return raw;
  if (typeof raw.toDate === 'function') {
    try { return raw.toDate().toISOString(); } catch (_) { return ''; }
  }
  if (raw._seconds) {
    return new Date(raw._seconds * 1000).toISOString();
  }
  return '';
}

// Create order from WalletScreen / CoinSellerScreen
app.post('/api/create-order', async (req, res) => {
  try {
    const body = req.body || {};
    const uid = String(body.userUid || body.uid || '').trim();
    const numericId = Number(body.targetNumericId || body.userNumericId || body.numericId || 0) || 0;
    const coins = Number(body.coins || 0) || 0;
    const usdAmount = Number(body.usdAmount || body.amount || body.priceUsd || 0) || 0;
    const now = new Date();
    const stamp = `${now.getFullYear()}${String(now.getMonth() + 1).padStart(2, '0')}${String(now.getDate()).padStart(2, '0')}${String(now.getHours()).padStart(2, '0')}${String(now.getMinutes()).padStart(2, '0')}${String(now.getSeconds()).padStart(2, '0')}`;
    const orderRef = `${stamp}${numericId}${String(now.getMilliseconds()).padStart(4, '0')}`;
    const binancePayId = process.env.BINANCE_PAY_ID || '1059643208';

    pendingOrders.set(orderRef, {
      userUid: uid,
      userNumericId: numericId,
      targetNumericId: numericId,
      coins,
      priceUsd: usdAmount,
      status: 'PENDING',
      createdAt: Date.now()
    });

    if (firestoreDb) {
      await firestoreDb.collection('coin_recharges').doc(orderRef).set({
        orderRef,
        uid,
        sellerNumericId: String(numericId),
        numericId,
        coins,
        usdAmount,
        paymentMethod: 'Binance Pay (USDT)',
        currency: 'USDT',
        credited: false,
        status: 'PENDING',
        timestamp: firestoreFieldValue.serverTimestamp()
      }, { merge: true });
    }

    return res.status(200).json({
      success: true,
      status: 'PENDING',
      verified: false,
      orderRef,
      binancePayId,
      checkoutUrl: ''
    });
  } catch (e) {
    return res.status(500).json({ error: e.message });
  }
});

// Verify payment status from WalletScreen / CoinSellerScreen
app.post('/api/verify-payment', async (req, res) => {
  try {
    const body = req.body || {};
    const orderRef = String(body.orderRef || body.txnId || '').trim();
    if (!orderRef) {
      return res.status(400).json({ verified: false, message: 'orderRef is required' });
    }

    const memOrder = pendingOrders.get(orderRef);
    if (memOrder && (memOrder.status === 'PAID' || memOrder.status === 'VERIFIED_SUCCESS')) {
      return res.status(200).json({ verified: true, credited: false });
    }

    if (firestoreDb) {
      const snap = await firestoreDb.collection('coin_recharges').doc(orderRef).get();
      if (snap.exists) {
        const d = snap.data() || {};
        const st = String(d.status || '').toUpperCase();
        if (st === 'VERIFIED_SUCCESS' || st === 'PAID' || st === 'APPROVED' || st === 'COMPLETED') {
          return res.status(200).json({
            verified: true,
            credited: d.credited === true
          });
        }
      }
    }

    return res.status(200).json({
      verified: false,
      message: 'Payment not received yet'
    });
  } catch (e) {
    return res.status(500).json({ verified: false, error: e.message });
  }
});

// Super Admin Overview (Users, Levels, Agencies, Orders, Withdrawals, All App Activity)
app.get('/api/admin/overview', async (req, res) => {
  try {
    if (!firestoreDb) {
      return res.status(200).json({
        stats: { totalRevenueUsd: 0, totalUserCoins: 0, totalUnpaidPoints: 0, totalUsers: 0, totalAgencies: 0, totalActivities: 0 },
        userOrders: [],
        sellerOrders: [],
        withdrawals: [],
        users: [],
        agencies: [],
        activities: []
      });
    }

    const [
      usersSnap,
      agenciesSnap,
      agencyReqsSnap,
      sellerRechargesSnap,
      userRechargesSnap,
      reqsSnap,
      wdrSnap,
      transfersSnap,
      exchangesSnap,
      roomsSnap,
      winnersSnap
    ] = await Promise.all([
      firestoreDb.collection('users').get(),
      firestoreDb.collection('agencies').get(),
      firestoreDb.collection('agency_requests').get().catch(() => ({ docs: [] })),
      firestoreDb.collection('coin_recharges').get(),
      firestoreDb.collection('recharge_orders').get().catch(() => ({ docs: [] })),
      firestoreDb.collection('recharge_requests').get().catch(() => ({ docs: [] })),
      firestoreDb.collection('withdrawals').get().catch(() => ({ docs: [] })),
      firestoreDb.collection('coin_transfers').limit(100).get().catch(() => ({ docs: [] })),
      firestoreDb.collection('point_exchanges').limit(100).get().catch(() => ({ docs: [] })),
      firestoreDb.collection('rooms').limit(100).get().catch(() => ({ docs: [] })),
      firestoreDb.collection('game_square_winners').limit(100).get().catch(() => ({ docs: [] }))
    ]);

    const users = [];
    let totalUserCoins = 0;
    let totalUnpaidPoints = 0;

    usersSnap.forEach((doc) => {
      const d = doc.data() || {};
      const coins = Number(d.coins || 0) || 0;
      const sellerCoins = Number(d.sellerCoins || 0) || 0;
      const pts = Number(d.points || 0) || 0;
      totalUserCoins += coins;
      totalUnpaidPoints += pts;

      const hostLevel = Number(d.hostLevel || d.hostLv || 1) || 1;
      const isAgent = d.isAgent === true || d.isCoinSeller === true || String(d.agencyId || '').trim().length > 0;
      let agentLevel = Number(d.agentLevel || d.sellerLevelNum || 0) || 0;
      const lvlTxt = String(d.sellerLevel || '').toLowerCase();
      if (!agentLevel) {
        if (lvlTxt.includes('senior')) agentLevel = 3;
        else if (lvlTxt.includes('standard')) agentLevel = 2;
        else if (isAgent) agentLevel = 1;
      }

      users.push({
        uid: doc.id,
        name: d.name || d.displayName || 'User',
        numericId: d.numericId || '',
        coins,
        sellerCoins,
        points: pts,
        hostLevel,
        agentLevel,
        sellerLevel: d.sellerLevel || (agentLevel >= 3 ? 'Senior Seller' : agentLevel === 2 ? 'Standard Seller' : agentLevel === 1 ? 'Beginner Seller' : 'None'),
        agencyId: d.agencyId || '',
        isHost: d.isHost === true || hostLevel > 1 || pts > 0,
        isFaceVerified: d.isFaceVerified === true,
        isBanned: d.isBanned === true,
        isAgent,
        isCoinSeller: d.isCoinSeller === true || isAgent
      });
    });

    const agencies = [];
    const seenAgencyIds = new Set();

    agenciesSnap.forEach((doc) => {
      const d = doc.data() || {};
      const aid = String(d.agencyId || doc.id);
      seenAgencyIds.add(aid);
      agencies.push({
        id: doc.id,
        agencyId: aid,
        name: d.name || d.agencyName || 'Agency',
        ownerName: d.ownerName || '',
        ownerNumericId: d.ownerNumericId || '',
        ownerUid: d.ownerUid || '',
        phone: d.phone || '',
        country: d.country || '',
        status: d.status || 'APPROVED',
        centerLevel: Number(d.centerLevel || d.level || 1) || 1,
        commissionRate: d.commissionRate || d.rate || 'default',
        totalHosts: Number(d.totalHosts || 0) || 0,
        withdrawnCommissionPoints: Number(d.withdrawnCommissionPoints || 0) || 0
      });
    });

    agencyReqsSnap.forEach((doc) => {
      const d = doc.data() || {};
      const aid = String(d.agencyId || doc.id);
      if (!seenAgencyIds.has(aid)) {
        seenAgencyIds.add(aid);
        agencies.push({
          id: doc.id,
          agencyId: aid,
          name: d.name || d.agencyName || 'Agency Request',
          ownerName: d.ownerName || d.applicantName || '',
          ownerNumericId: d.ownerNumericId || d.numericId || '',
          ownerUid: d.ownerUid || d.uid || '',
          phone: d.phone || '',
          country: d.country || '',
          status: d.status || 'PENDING',
          centerLevel: Number(d.centerLevel || d.level || 1) || 1,
          commissionRate: d.commissionRate || 'default',
          totalHosts: Number(d.totalHosts || 0) || 0,
          withdrawnCommissionPoints: Number(d.withdrawnCommissionPoints || 0) || 0
        });
      }
    });

    const sellerOrders = [];
    let totalRevenueUsd = 0;
    const activities = [];

    sellerRechargesSnap.forEach((doc) => {
      const d = doc.data() || {};
      const st = String(d.status || 'PENDING').toUpperCase();
      const usd = Number(d.usdAmount || d.amount || 0) || 0;
      const coins = Number(d.coins || 0) || 0;
      if (st === 'VERIFIED_SUCCESS' || st === 'PAID' || st === 'APPROVED' || st === 'COMPLETED') {
        totalRevenueUsd += usd;
      }
      const ref = d.orderRef || doc.id;
      sellerOrders.push({
        orderRef: ref,
        sellerName: d.sellerName || '',
        paymentMethod: d.paymentMethod || 'Binance Pay (USDT)',
        coins,
        usdAmount: usd,
        binanceTxId: d.binanceTxId || d.transactionId || '',
        proofScreenshot: d.proofScreenshot || d.screenshotUrl || '',
        status: st
      });
      activities.push({
        cat: 'ORDER',
        actor: `Seller ${d.sellerName || d.sellerNumericId || ''}`.trim(),
        target: `Ref ${ref}`,
        val: `+${coins} Coins ($${usd})`,
        status: st,
        time: fmtTs(d.timestamp || d.createdAt)
      });
    });

    const userOrders = [];
    userRechargesSnap.forEach((doc) => {
      const d = doc.data() || {};
      const ref = d.orderRef || doc.id;
      const coins = Number(d.coins || 0) || 0;
      const usd = Number(d.usdAmount || d.amount || 0) || 0;
      const st = String(d.status || 'PENDING').toUpperCase();
      userOrders.push({
        orderRef: ref,
        numericId: d.numericId || d.userNumericId || '',
        coins,
        usdAmount: usd,
        binanceTxId: d.binanceTxId || d.transactionId || '',
        proofScreenshot: d.proofScreenshot || d.screenshotUrl || '',
        status: st
      });
      activities.push({
        cat: 'ORDER',
        actor: `User ID ${d.numericId || d.userNumericId || d.uid || ''}`.trim(),
        target: `Ref ${ref}`,
        val: `+${coins} Coins ($${usd})`,
        status: st,
        time: fmtTs(d.timestamp || d.createdAt)
      });
    });

    reqsSnap.forEach((doc) => {
      const d = doc.data() || {};
      const ref = d.orderRef || doc.id;
      const existsInSeller = sellerOrders.some((x) => x.orderRef === ref);
      const existsInUser = userOrders.some((x) => x.orderRef === ref);
      if (!existsInSeller && !existsInUser) {
        const coins = Number(d.coins || 0) || 0;
        const usd = Number(d.usdAmount || d.amount || 0) || 0;
        const st = String(d.status || 'PENDING').toUpperCase();
        userOrders.push({
          orderRef: ref,
          numericId: d.userNumericId || d.sellerNumericId || '',
          coins,
          usdAmount: usd,
          binanceTxId: d.binanceTxId || d.transactionId || '',
          proofScreenshot: d.proofScreenshot || d.screenshotUrl || '',
          status: st
        });
      }
    });

    const withdrawals = [];
    wdrSnap.forEach((doc) => {
      const d = doc.data() || {};
      const pts = Number(d.points || 0) || 0;
      const usd = Number(d.usdAmount || 0) || 0;
      const st = String(d.status || 'PENDING').toUpperCase();
      withdrawals.push({
        id: doc.id,
        userName: d.userName || d.name || 'Host',
        method: d.method || '',
        account: d.account || '',
        points: pts,
        usdAmount: usd,
        status: st
      });
      activities.push({
        cat: 'WITHDRAW',
        actor: d.userName || d.userNumericId || 'Host',
        target: `${d.method || ''} / ${d.account || ''}`,
        val: `${pts} Pts ($${usd})`,
        status: st,
        time: fmtTs(d.createdAt || d.timestamp)
      });
    });

    transfersSnap.forEach((doc) => {
      const d = doc.data() || {};
      activities.push({
        cat: 'TRANSFER',
        actor: `${d.sellerName || ''} (${d.sellerNumericId || d.sellerUid || ''})`.trim(),
        target: `To ID ${d.receiverId || d.receiverUid || ''}`,
        val: `${Number(d.coins || 0)} Coins`,
        status: d.salesMethod || 'TRANSFER',
        time: fmtTs(d.timestamp || d.createdAt)
      });
    });

    exchangesSnap.forEach((doc) => {
      const d = doc.data() || {};
      activities.push({
        cat: 'EXCHANGE',
        actor: d.uid || 'Agent',
        target: 'Points -> Seller Coins',
        val: `+${Number(d.coinsAdded || 0)} Coins (-${Number(d.pointsDeducted || 0)} Pts)`,
        status: d.rate || 'EXCHANGED',
        time: fmtTs(d.timestamp || d.createdAt)
      });
    });

    roomsSnap.forEach((doc) => {
      const d = doc.data() || {};
      activities.push({
        cat: 'ROOM',
        actor: d.ownerName || d.hostName || doc.id,
        target: d.title || d.roomName || doc.id,
        val: `Seats: ${Number(d.activeSeats || 0)}`,
        status: d.status || 'ACTIVE',
        time: fmtTs(d.updatedAt || d.createdAt)
      });
    });

    winnersSnap.forEach((doc) => {
      const d = doc.data() || {};
      activities.push({
        cat: 'GAME',
        actor: d.name || d.uid || 'Player',
        target: d.gameTitle || d.gameId || 'Game',
        val: d.mult || '',
        status: 'WIN',
        time: fmtTs(d.createdAt || d.timestamp)
      });
    });

    activities.sort((a, b) => String(b.time || '').localeCompare(String(a.time || '')));

    return res.status(200).json({
      stats: {
        totalRevenueUsd,
        totalUserCoins,
        totalUnpaidPoints,
        totalUsers: users.length,
        totalAgencies: agencies.length,
        totalActivities: activities.length
      },
      userOrders,
      sellerOrders,
      withdrawals,
      users,
      agencies,
      activities: activities.slice(0, 200)
    });
  } catch (e) {
    return res.status(500).json({ error: e.message });
  }
});

// Approve / Reject Seller Order
app.post('/api/admin/seller-order', async (req, res) => {
  try {
    if (!firestoreDb) return res.status(500).json({ error: 'Firestore not configured' });
    const { orderRef, action } = req.body || {};
    const actUpper = String(action || '').toUpperCase();
    const refDoc = firestoreDb.collection('coin_recharges').doc(String(orderRef));

    await firestoreDb.runTransaction(async (tx) => {
      const snap = await tx.get(refDoc);
      if (!snap.exists) throw new Error('Order not found');
      const d = snap.data() || {};
      if (actUpper === 'APPROVE') {
        if (d.credited !== true && d.uid) {
          const coins = Number(d.coins || 0) || 0;
          const usd = Number(d.usdAmount || d.amount || 0) || 0;
          const prevMax = Number(d.maxSingleRechargeUsd || 0) || 0;
          const nextMax = Math.max(prevMax, usd);
          const nextLevel = nextMax >= 3000 ? 'Senior Seller' : nextMax >= 200 ? 'Standard Seller' : 'Beginner Seller';
          tx.set(firestoreDb.collection('users').doc(String(d.uid)), {
            sellerCoins: firestoreFieldValue.increment(coins),
            maxSingleRechargeUsd: nextMax,
            lastRechargeUsd: usd,
            sellerLevel: nextLevel
          }, { merge: true });
        }
        tx.set(refDoc, {
          status: 'VERIFIED_SUCCESS',
          credited: true,
          verifiedAt: firestoreFieldValue.serverTimestamp()
        }, { merge: true });
      } else if (actUpper === 'REJECT') {
        tx.set(refDoc, {
          status: 'REJECTED',
          rejectedAt: firestoreFieldValue.serverTimestamp()
        }, { merge: true });
      }
    });

    return res.json({ ok: true });
  } catch (e) {
    return res.status(500).json({ error: e.message });
  }
});

// Approve / Reject User Order
app.post('/api/admin/user-order', async (req, res) => {
  try {
    if (!firestoreDb) return res.status(500).json({ error: 'Firestore not configured' });
    const { orderRef, action } = req.body || {};
    const actUpper = String(action || '').toUpperCase();
    const refDoc = firestoreDb.collection('recharge_orders').doc(String(orderRef));
    const reqDoc = firestoreDb.collection('recharge_requests').doc(String(orderRef));

    const snap = await refDoc.get();
    const fallbackSnap = snap.exists ? snap : await reqDoc.get();
    if (!fallbackSnap.exists) return res.status(404).json({ error: 'Order not found' });

    const d = fallbackSnap.data() || {};
    if (actUpper === 'APPROVE') {
      if (d.credited !== true && (d.uid || d.userUid)) {
        const targetUid = String(d.uid || d.userUid);
        const coins = Number(d.coins || 0) || 0;
        await firestoreDb.collection('users').doc(targetUid).set({
          coins: firestoreFieldValue.increment(coins)
        }, { merge: true });
      }
      await Promise.all([
        refDoc.set({ status: 'APPROVED', credited: true }, { merge: true }),
        reqDoc.set({ status: 'APPROVED', credited: true }, { merge: true })
      ]);
    } else if (actUpper === 'REJECT') {
      await Promise.all([
        refDoc.set({ status: 'REJECTED' }, { merge: true }),
        reqDoc.set({ status: 'REJECTED' }, { merge: true })
      ]);
    }
    return res.json({ ok: true });
  } catch (e) {
    return res.status(500).json({ error: e.message });
  }
});

// Withdrawal Paid / Reject
app.post('/api/admin/withdrawal', async (req, res) => {
  try {
    if (!firestoreDb) return res.status(500).json({ error: 'Firestore not configured' });
    const { requestId, action } = req.body || {};
    const st = String(action || '').toUpperCase() === 'PAID' ? 'PAID' : 'REJECTED';
    await firestoreDb.collection('withdrawals').doc(String(requestId)).set({
      status: st,
      processedAt: firestoreFieldValue.serverTimestamp()
    }, { merge: true });
    return res.json({ ok: true });
  } catch (e) {
    return res.status(500).json({ error: e.message });
  }
});

// User Control (+Coins, Face, Ban, Host Level, Agent Level)
app.post('/api/admin/user-control', async (req, res) => {
  try {
    if (!firestoreDb) return res.status(500).json({ error: 'Firestore not configured' });
    const {
      uid,
      addCoins,
      toggleFace,
      toggleBan,
      hostLevel,
      isHost,
      agentLevel,
      sellerLevelNum,
      sellerLevel,
      isAgent,
      isCoinSeller
    } = req.body || {};

    if (!uid) return res.status(400).json({ error: 'uid required' });
    const uRef = firestoreDb.collection('users').doc(String(uid));
    const snap = await uRef.get();
    const cur = snap.exists ? (snap.data() || {}) : {};
    const patch = {};

    if (typeof addCoins === 'number' && !isNaN(addCoins) && addCoins !== 0) {
      patch.coins = firestoreFieldValue.increment(addCoins);
    }
    if (toggleFace) {
      patch.isFaceVerified = !(cur.isFaceVerified === true);
    }
    if (toggleBan) {
      patch.isBanned = !(cur.isBanned === true);
    }
    if (hostLevel !== undefined && !isNaN(Number(hostLevel))) {
      patch.hostLevel = Math.max(1, Number(hostLevel));
      patch.isHost = isHost !== undefined ? Boolean(isHost) : Number(hostLevel) > 1;
    }
    if (agentLevel !== undefined && !isNaN(Number(agentLevel))) {
      const lv = Math.max(0, Number(agentLevel));
      patch.agentLevel = lv;
      patch.sellerLevelNum = sellerLevelNum !== undefined ? Number(sellerLevelNum) : lv;
      patch.sellerLevel = sellerLevel || (lv >= 3 ? 'Senior Seller' : lv === 2 ? 'Standard Seller' : lv === 1 ? 'Beginner Seller' : 'None');
      patch.isAgent = isAgent !== undefined ? Boolean(isAgent) : lv > 0;
      patch.isCoinSeller = isCoinSeller !== undefined ? Boolean(isCoinSeller) : lv > 0;
      if (lv === 0) {
        patch.role = 'user';
        patch.agencyId = '';
      } else if (!cur.role || cur.role === 'user') {
        patch.role = 'agent';
      }
    }

    await uRef.set(patch, { merge: true });
    return res.json({ ok: true });
  } catch (e) {
    return res.status(500).json({ error: e.message });
  }
});

// Update Host Center / Agency Level & Commission
app.post('/api/admin/update-agency', async (req, res) => {
  try {
    if (!firestoreDb) return res.status(500).json({ error: 'Firestore not configured' });
    const { agencyId, centerLevel, level, commissionRate } = req.body || {};
    const id = String(agencyId || '').trim();
    if (!id) return res.status(400).json({ error: 'agencyId required' });

    const patch = { updatedAt: firestoreFieldValue.serverTimestamp() };
    if (centerLevel !== undefined && !isNaN(Number(centerLevel))) {
      patch.centerLevel = Math.max(1, Number(centerLevel));
      patch.level = Math.max(1, Number(centerLevel));
    } else if (level !== undefined && !isNaN(Number(level))) {
      patch.centerLevel = Math.max(1, Number(level));
      patch.level = Math.max(1, Number(level));
    }
    if (commissionRate !== undefined) {
      patch.commissionRate = commissionRate;
    }

    await firestoreDb.collection('agencies').doc(id).set(patch, { merge: true });
    return res.json({ ok: true });
  } catch (e) {
    return res.status(500).json({ error: e.message });
  }
});

// Transfer Agency Ownership
app.post('/api/admin/transfer-agency', async (req, res) => {
  try {
    if (!firestoreDb) return res.status(500).json({ error: 'Firestore not configured' });
    const { agencyId, newOwnerNumericId } = req.body || {};
    const id = String(agencyId || '').trim();
    const numId = Number(newOwnerNumericId);
    if (!id || isNaN(numId)) return res.status(400).json({ error: 'agencyId and newOwnerNumericId required' });

    const q = await firestoreDb.collection('users').where('numericId', '==', numId).limit(1).get();
    if (q.empty) return res.status(404).json({ error: 'New owner user not found' });

    const newOwnerDoc = q.docs[0];
    const newOwnerData = newOwnerDoc.data() || {};
    const agRef = firestoreDb.collection('agencies').doc(id);
    const agSnap = await agRef.get();
    const agData = agSnap.exists ? (agSnap.data() || {}) : {};

    await agRef.set({
      ownerNumericId: numId,
      ownerUid: newOwnerDoc.id,
      ownerName: newOwnerData.name || newOwnerData.displayName || '',
      updatedAt: firestoreFieldValue.serverTimestamp()
    }, { merge: true });

    await newOwnerDoc.ref.set({
      isAgent: true,
      role: 'agent',
      agencyId: id,
      agencyName: agData.name || `Agency ${id}`
    }, { merge: true });

    if (agData.ownerUid && String(agData.ownerUid) !== newOwnerDoc.id) {
      await firestoreDb.collection('users').doc(String(agData.ownerUid)).set({
        isAgent: false,
        role: 'user',
        agencyId: '',
        agencyName: ''
      }, { merge: true });
    }

    return res.json({ ok: true, message: `Agency ${id} transferred to ${numId}` });
  } catch (e) {
    return res.status(500).json({ error: e.message });
  }
});

// Create Agency / Promote User to Agent
app.post('/api/admin/create-agency', async (req, res) => {
  try {
    if (!firestoreDb) return res.status(500).json({ error: 'Firestore not configured' });
    const { agencyId, agencyName, ownerNumericId, ownerUid, centerLevel, level } = req.body || {};
    const id = String(agencyId || ownerNumericId || '').trim();
    if (!id) return res.status(400).json({ error: 'agencyId required' });

    let resolvedOwnerUid = String(ownerUid || '').trim();
    const numId = Number(ownerNumericId || id);
    if (!resolvedOwnerUid && !isNaN(numId) && numId > 0) {
      const q = await firestoreDb.collection('users').where('numericId', '==', numId).limit(1).get();
      if (!q.empty) resolvedOwnerUid = q.docs[0].id;
    }

    const patch = {
      agencyId: id,
      status: 'APPROVED',
      updatedAt: firestoreFieldValue.serverTimestamp()
    };
    if (agencyName) patch.name = String(agencyName);
    if (ownerNumericId !== undefined) patch.ownerNumericId = !isNaN(numId) ? numId : ownerNumericId;
    if (resolvedOwnerUid) patch.ownerUid = resolvedOwnerUid;
    if (centerLevel !== undefined || level !== undefined) {
      const lv = Math.max(1, Number(centerLevel !== undefined ? centerLevel : level) || 1);
      patch.centerLevel = lv;
      patch.level = lv;
    }

    await firestoreDb.collection('agencies').doc(id).set(patch, { merge: true });

    if (resolvedOwnerUid) {
      await firestoreDb.collection('users').doc(resolvedOwnerUid).set({
        isAgent: true,
        role: 'agent',
        agencyId: id,
        ...(agencyName ? { agencyName: String(agencyName) } : {})
      }, { merge: true });
    }
    return res.json({ ok: true });
  } catch (e) {
    return res.status(500).json({ error: e.message });
  }
});

// Approve / Reject Agency Request
app.post('/api/admin/respond-agency', async (req, res) => {
  try {
    if (!firestoreDb) return res.status(500).json({ error: 'Firestore not configured' });
    const { agencyId, approve } = req.body || {};
    const id = String(agencyId || '').trim();
    const agRef = firestoreDb.collection('agencies').doc(id);
    const reqRef = firestoreDb.collection('agency_requests').doc(id);
    const snap = await agRef.get();
    const reqSnap = snap.exists ? snap : await reqRef.get();
    const d = reqSnap.exists ? (reqSnap.data() || {}) : {};
    const newStatus = approve ? 'APPROVED' : 'REJECTED';

    await Promise.all([
      agRef.set({
        agencyId: id,
        name: d.name || d.agencyName || `Agency ${id}`,
        ownerName: d.ownerName || d.applicantName || '',
        ownerNumericId: d.ownerNumericId || d.numericId || '',
        ownerUid: d.ownerUid || d.uid || '',
        phone: d.phone || '',
        country: d.country || '',
        status: newStatus
      }, { merge: true }),
      reqRef.set({ status: newStatus }, { merge: true })
    ]);

    if (d.ownerUid || d.uid) {
      const targetUid = String(d.ownerUid || d.uid);
      await firestoreDb.collection('users').doc(targetUid).set({
        isAgent: Boolean(approve),
        role: approve ? 'agent' : 'user',
        agencyId: approve ? id : '',
        agencyName: approve ? (d.name || d.agencyName || '') : ''
      }, { merge: true });
    }
    return res.json({ ok: true });
  } catch (e) {
    return res.status(500).json({ error: e.message });
  }
});

// Remove Agent Status
app.post('/api/admin/remove-agency', async (req, res) => {
  try {
    if (!firestoreDb) return res.status(500).json({ error: 'Firestore not configured' });
    const { agencyId, ownerUid } = req.body || {};
    const id = String(agencyId || '').trim();
    let targetUid = String(ownerUid || '').trim();

    if (id) {
      const agRef = firestoreDb.collection('agencies').doc(id);
      const snap = await agRef.get();
      if (snap.exists) {
        const d = snap.data() || {};
        if (!targetUid && d.ownerUid) targetUid = String(d.ownerUid);
        await agRef.set({ status: 'REMOVED' }, { merge: true });
      }
    }

    if (targetUid) {
      await firestoreDb.collection('users').doc(targetUid).set({
        isAgent: false,
        role: 'user',
        agencyId: '',
        agencyName: ''
      }, { merge: true });
    }
    return res.json({ ok: true });
  } catch (e) {
    return res.status(500).json({ error: e.message });
  }
});

// Permanently Delete Agency
app.post('/api/admin/delete-agency', async (req, res) => {
  try {
    if (!firestoreDb) return res.status(500).json({ error: 'Firestore not configured' });
    const { agencyId } = req.body || {};
    const id = String(agencyId || '').trim();
    if (!id) return res.status(400).json({ error: 'agencyId required' });

    const agRef = firestoreDb.collection('agencies').doc(id);
    const snap = await agRef.get();
    const d = snap.exists ? (snap.data() || {}) : {};
    await agRef.delete();
    await firestoreDb.collection('agency_requests').doc(id).delete().catch(() => {});

    if (d.ownerUid) {
      await firestoreDb.collection('users').doc(String(d.ownerUid)).set({
        isAgent: false,
        role: 'user',
        agencyId: '',
        agencyName: ''
      }, { merge: true });
    }
    return res.json({ ok: true });
  } catch (e) {
    return res.status(500).json({ error: e.message });
  }
});

// Permanently Delete User
app.post('/api/admin/delete-user', async (req, res) => {
  try {
    if (!firestoreDb) return res.status(500).json({ error: 'Firestore not configured' });
    const { uid } = req.body || {};
    const targetUid = String(uid || '').trim();
    if (!targetUid) return res.status(400).json({ error: 'uid required' });

    await firestoreDb.collection('users').doc(targetUid).delete();
    await firestoreDb.collection('hosts').doc(targetUid).delete().catch(() => {});
    return res.json({ ok: true });
  } catch (e) {
    return res.status(500).json({ error: e.message });
  }
});

const PORT = process.env.PORT || 3000;

server.listen(PORT, () => {
  console.log('Agora and Socket Server listening on port ' + PORT);
});
