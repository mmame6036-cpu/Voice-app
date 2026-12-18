const express = require('express');
const cors = require('cors');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const fbApp = require('firebase-admin/app');
const fbFs = require('firebase-admin/firestore');
const FV = fbFs.FieldValue;
const { RtcTokenBuilder, RtcRole } = require('agora-token');

const app = express();
app.use(cors());
app.use(express.json({ limit: '15mb' }));

function pick(a, b, c, d) {
  const arr = [a, b, c, d];
  for (let i = 0; i < arr.length; i++) {
    if (arr[i] !== undefined && arr[i] !== null && arr[i] !== '') return arr[i];
  }
  return '';
}

function fmtTs(raw) {
  if (!raw) return '';
  if (typeof raw === 'string') return raw;
  if (typeof raw.toDate === 'function') {
    try { return raw.toDate().toISOString(); } catch (_) { return ''; }
  }
  if (raw._seconds) return new Date(raw._seconds * 1000).toISOString();
  return '';
}

let db = null;
try {
  const ps = ['/etc/secrets/serviceAccountKey.json', path.join(process.cwd(), 'serviceAccountKey.json')];
  for (let i = 0; i < ps.length; i++) {
    if (fs.existsSync(ps[i])) {
      const sa = JSON.parse(fs.readFileSync(ps[i], 'utf8'));
      if (fbApp.getApps().length === 0) fbApp.initializeApp({ credential: fbApp.cert(sa) });
      db = fbFs.getFirestore();
      console.log('Firebase Admin initialized successfully.');
      break;
    }
  }
} catch (e) { console.error('Firebase init error:', e.message); }

const APP_ID = pick(process.env.AGORA_APP_ID, process.env.AGORAApp_ID);
const APP_CERT = pick(process.env.AGORA_APP_CERTIFICATE, process.env.AGORAApp_Certificate);
const PAY_ID = pick(process.env.BINANCE_PAY_ID, '1059643208');
const mem = new Map();

// ============================================================================
// SERVER-AUTHORITATIVE DRAGON VS TIGER ENGINE (30s LIVE MULTIPLAYER CYCLE)
// ============================================================================
const DT_BET_MS = 20000;
const DT_REVEAL_MS = 5000;
const DT_SETTLE_MS = 5000;

let dtInterval = null;
let dtLastActivity = Date.now();
let dtBusy = false;

let dtState = {
  roundId: '',
  roundNumber: 0,
  phase: 'BETTING',
  roundStartTime: 0,
  roundEndTime: 0,
  revealEndTime: 0,
  nextRoundTime: 0,
  pot: { dragon: 0, tie: 0, tiger: 0 },
  totalPot: 0,
  dragonCard: null,
  tigerCard: null,
  winner: null,
  topWinners: [],
  history: []
};

function drawTwoCards() {
  const suits = ['S', 'H', 'D', 'C'];
  const deck = [];
  for (let s = 0; s < suits.length; s++) {
    for (let r = 1; r <= 13; r++) {
      deck.push({ rank: r, suit: suits[s] });
    }
  }
  for (let i = deck.length - 1; i > 0; i--) {
    const j = crypto.randomInt(0, i + 1);
    const tmp = deck[i];
    deck[i] = deck[j];
    deck[j] = tmp;
  }
  return { dragonCard: deck[0], tigerCard: deck[1] };
}

async function syncDtStateToFirestore() {
  if (!db) return;
  try {
    await db.collection('games').doc('dragon_tiger').set({
      roundId: dtState.roundId,
      roundNumber: dtState.roundNumber,
      phase: dtState.phase,
      roundStartTime: dtState.roundStartTime,
      roundEndTime: dtState.roundEndTime,
      revealEndTime: dtState.revealEndTime,
      nextRoundTime: dtState.nextRoundTime,
      pot: dtState.pot,
      totalPot: dtState.totalPot,
      dragonCard: dtState.dragonCard,
      tigerCard: dtState.tigerCard,
      winner: dtState.winner,
      topWinners: dtState.topWinners,
      history: dtState.history,
      serverNow: Date.now()
    }, { merge: true });
  } catch (e) {
    console.error('DT sync error:', e.message);
  }
}

async function startNewDtRound() {
  const now = Date.now();
  const nextNum = dtState.roundNumber + 1;
  const roundId = 'dt_' + now + '_' + nextNum;

  dtState = {
    roundId,
    roundNumber: nextNum,
    phase: 'BETTING',
    roundStartTime: now,
    roundEndTime: now + DT_BET_MS,
    revealEndTime: now + DT_BET_MS + DT_REVEAL_MS,
    nextRoundTime: now + DT_BET_MS + DT_REVEAL_MS + DT_SETTLE_MS,
    pot: { dragon: 0, tie: 0, tiger: 0 },
    totalPot: 0,
    dragonCard: null,
    tigerCard: null,
    winner: null,
    topWinners: [],
    history: dtState.history.slice(0, 20)
  };

  await syncDtStateToFirestore();
}

async function revealDtRound() {
  const { dragonCard, tigerCard } = drawTwoCards();
  let winner = 'tie';
  let shortCode = 'Tie';
  if (dragonCard.rank > tigerCard.rank) {
    winner = 'dragon';
    shortCode = 'D';
  } else if (tigerCard.rank > dragonCard.rank) {
    winner = 'tiger';
    shortCode = 'T';
  }

  dtState.phase = 'REVEALING';
  dtState.dragonCard = dragonCard;
  dtState.tigerCard = tigerCard;
  dtState.winner = winner;
  dtState.history = [shortCode].concat(dtState.history).slice(0, 20);

  await syncDtStateToFirestore();
}

async function settleDtRound() {
  dtState.phase = 'SETTLEMENT';
  const roundId = dtState.roundId;
  const winner = dtState.winner;
  const winnersList = [];
  let totalRoundBets = dtState.totalPot;
  let totalRoundPayouts = 0;

  if (db && roundId) {
    try {
      const betsSnap = await db.collection('games').doc('dragon_tiger')
        .collection('rounds').doc(roundId).collection('bets').get();

      for (const betDoc of betsSnap.docs) {
        const uid = betDoc.id;
        let paidAmount = 0;
        let bData = betDoc.data();

        await db.runTransaction(async (t) => {
          const freshBet = await t.get(betDoc.ref);
          if (!freshBet.exists) return;
          const d = freshBet.data();
          if (d.paid === true) return;

          const dBet = Number(pick(d.dragon, 0));
          const tBet = Number(pick(d.tiger, 0));
          const tieBet = Number(pick(d.tie, 0));

          let payout = 0;
          if (winner === 'dragon') payout = dBet * 2;
          else if (winner === 'tiger') payout = tBet * 2;
          else if (winner === 'tie') payout = tieBet * 22;

          t.update(betDoc.ref, {
            paid: true,
            wonAmount: payout,
            winnerSide: winner,
            settledAt: Date.now()
          });

          if (payout > 0) {
            const userRef = db.collection('users').doc(uid);
            t.set(userRef, { coins: FV.increment(payout) }, { merge: true });
          }
          paidAmount = payout;
        });

        if (paidAmount > 0) {
          totalRoundPayouts += paidAmount;
          winnersList.push({
            uid,
            name: String(pick(bData.userName, 'Player')),
            numericId: Number(pick(bData.numericId, 0)),
            wonAmount: paidAmount
          });

          if (paidAmount >= 10000 && bData.roomId) {
            db.collection('rooms').doc(String(bData.roomId)).collection('messages').add({
              sender: 'Dragon vs Tiger',
              senderUid: 'system_dt',
              message: String(pick(bData.userName, 'VIP')) + ' won ' + paidAmount + ' coins in Dragon vs Tiger!',
              isSystem: true,
              ts: Date.now()
            }).catch(() => {});
          }
        }
      }

      winnersList.sort((a, b) => b.wonAmount - a.wonAmount);
      dtState.topWinners = winnersList.slice(0, 3);

      const netProfit = totalRoundBets - totalRoundPayouts;
      await db.collection('games').doc('dragon_tiger_stats').set({
        totalRounds: FV.increment(1),
        totalBets: FV.increment(totalRoundBets),
        totalPayouts: FV.increment(totalRoundPayouts),
        netProfit: FV.increment(netProfit),
        updatedAt: Date.now()
      }, { merge: true });
    } catch (e) {
      console.error('DT settle error:', e.message);
    }
  }

  await syncDtStateToFirestore();
}

async function dtTick() {
  if (dtBusy) return;
  if (!db) return;
  dtBusy = true;
  try {
    const now = Date.now();

    if (!dtState.roundId) {
      const existing = await db.collection('games').doc('dragon_tiger').get();
      if (existing.exists) {
        const d = existing.data();
        dtState.roundNumber = Number(pick(d.roundNumber, 0));
        dtState.history = Array.isArray(d.history) ? d.history.slice(0, 20) : [];
      }
      await startNewDtRound();
      return;
    }

    if (dtState.phase === 'BETTING' && dtState.totalPot === 0 && (now - dtLastActivity > 180000)) {
      clearInterval(dtInterval);
      dtInterval = null;
      return;
    }

    if (dtState.phase === 'BETTING' && now >= dtState.roundEndTime) {
      await revealDtRound();
    } else if (dtState.phase === 'REVEALING' && now >= dtState.revealEndTime) {
      await settleDtRound();
    } else if (dtState.phase === 'SETTLEMENT' && now >= dtState.nextRoundTime) {
      await startNewDtRound();
    }
  } catch (e) {
    console.error('DT tick error:', e.message);
  } finally {
    dtBusy = false;
  }
}

function ensureDtLoopRunning() {
  dtLastActivity = Date.now();
  if (!db) return;
  if (!dtInterval) {
    dtTick();
    dtInterval = setInterval(dtTick, 1000);
  }
}

// ============================================================================
// ADMIN DASHBOARD HTML (Loads admin.html or public/admin.html)
// ============================================================================
function getAdminHtml() {
  const candidates = [
    path.join(process.cwd(), 'admin.html'),
    path.join(process.cwd(), 'public', 'admin.html'),
    path.join(process.cwd(), 'nile_admin_dashboard.html')
  ];
  for (let i = 0; i < candidates.length; i++) {
    try {
      if (fs.existsSync(candidates[i])) return fs.readFileSync(candidates[i], 'utf8');
    } catch (_) {}
  }
  return '<h2>admin.html not found on server. Please upload admin.html to the root or public/ folder.</h2>';
}

app.get('/', (req, res) => res.json({ status: 'NILE Live Server Running', firebaseConnected: Boolean(db), adminDashboard: '/admin' }));
app.get('/admin', (req, res) => { res.setHeader('Content-Type', 'text/html; charset=utf-8'); res.send(getAdminHtml()); });

// ============================================================================
// DRAGON VS TIGER API ENDPOINTS
// ============================================================================
app.all(['/api/game/dt/wake', '/api/game/dt/status'], async (req, res) => {
  ensureDtLoopRunning();
  res.json({
    success: true,
    serverNow: Date.now(),
    state: dtState
  });
});

app.post('/api/game/dt/bet', async (req, res) => {
  if (!db) return res.status(503).json({ success: false, error: 'Database offline' });
  ensureDtLoopRunning();

  try {
    const b = pick(req.body, {});
    const uid = String(pick(b.uid, '')).trim();
    const side = String(pick(b.side, '')).toLowerCase().trim();
    const amount = parseInt(String(pick(b.amount, '0')), 10);
    const userName = String(pick(b.userName, 'Player'));
    const numericId = Number(pick(b.numericId, 0));
    const roomId = String(pick(b.roomId, ''));

    if (!uid) return res.status(400).json({ success: false, error: 'Missing user ID' });
    if (['dragon', 'tiger', 'tie'].indexOf(side) === -1) {
      return res.status(400).json({ success: false, error: 'Invalid bet side' });
    }
    if ((isNaN(amount) ? true : (amount < 100 ? true : amount > 500000))) {
      return res.status(400).json({ success: false, error: 'Invalid bet amount (100 - 500,000)' });
    }

    const now = Date.now();
    if ((dtState.phase !== 'BETTING' ? true : now >= (dtState.roundEndTime - 800))) {
      return res.status(400).json({ success: false, error: 'Betting closed for this round' });
    }

    const activeRoundId = dtState.roundId;
    const userRef = db.collection('users').doc(uid);
    const gameRef = db.collection('games').doc('dragon_tiger');
    const betRef = gameRef.collection('rounds').doc(activeRoundId).collection('bets').doc(uid);

    let updatedCoins = 0;
    let updatedMyBets = { dragon: 0, tie: 0, tiger: 0 };

    await db.runTransaction(async (t) => {
      const userSnap = await t.get(userRef);
      const betSnap = await t.get(betRef);

      if (!userSnap.exists) throw new Error('User wallet not found');
      const currentCoins = Number(pick(userSnap.data().coins, 0));
      if (currentCoins < amount) throw new Error('Insufficient coins balance');

      const prevBet = betSnap.exists ? betSnap.data() : {};
      updatedMyBets = {
        dragon: Number(pick(prevBet.dragon, 0)) + (side === 'dragon' ? amount : 0),
        tie: Number(pick(prevBet.tie, 0)) + (side === 'tie' ? amount : 0),
        tiger: Number(pick(prevBet.tiger, 0)) + (side === 'tiger' ? amount : 0)
      };

      updatedCoins = currentCoins - amount;

      t.update(userRef, {
        coins: FV.increment(-amount),
        wealthExp: FV.increment(amount)
      });

      t.set(betRef, {
        uid,
        userName,
        numericId,
        roomId,
        dragon: updatedMyBets.dragon,
        tie: updatedMyBets.tie,
        tiger: updatedMyBets.tiger,
        paid: false,
        updatedAt: now
      }, { merge: true });

      const potField = 'pot.' + side;
      t.update(gameRef, {
        [potField]: FV.increment(amount),
        totalPot: FV.increment(amount)
      });
    });

    dtState.pot[side] = (dtState.pot[side] ? dtState.pot[side] : 0) + amount;
    dtState.totalPot = (dtState.totalPot ? dtState.totalPot : 0) + amount;

    if (roomId) {
      db.collection('rooms').doc(roomId).get().then((rSnap) => {
        if (rSnap.exists && rSnap.data().hostUid) {
          const rebate = Math.floor(amount * 0.02);
          if (rebate > 0) {
            db.collection('users').doc(String(rSnap.data().hostUid)).set({
              points: FV.increment(rebate)
            }, { merge: true }).catch(() => {});
          }
        }
      }).catch(() => {});
    }

    res.json({
      success: true,
      roundId: activeRoundId,
      newCoins: updatedCoins,
      myBets: updatedMyBets,
      pot: dtState.pot
    });
  } catch (e) {
    res.status(400).json({ success: false, error: e.message });
  }
});

// ============================================================================
// AGORA RTC TOKEN ENDPOINTS
// ============================================================================
function tok(req, res) {
  try {
    const b = pick(req.body, {});
    const ch = pick(req.query.channelName, req.query.channel, req.params.channel, b.channelName);
    const chF = pick(ch, 'habesha_vip_room');
    const uid = parseInt(String(pick(req.query.uid, req.params.uid, b.uid, '0')), 10);
    const rl = String(pick(req.query.role, req.params.role, b.role, 'publisher')).toLowerCase();
    const role = ['audience', 'subscriber', '2'].indexOf(rl) !== -1 ? RtcRole.SUBSCRIBER : RtcRole.PUBLISHER;
    const ts = Math.floor(Date.now() / 1000) + 86400;
    const token = RtcTokenBuilder.buildTokenWithUid(APP_ID, APP_CERT, chF, uid, role, ts, ts);
    res.json({ token, rtcToken: token, channelName: chF, uid });
  } catch (e) { res.status(500).json({ error: e.message }); }
}
app.get(['/token', '/rtcToken', '/getToken', '/rtc/:channel/:role/:tokentype/:uid'], tok);
app.post(['/token', '/rtcToken', '/getToken'], tok);

// ============================================================================
// BINANCE PAY & SUPER ADMIN ENDPOINTS
// ============================================================================
app.post(['/create-order', '/api/create-order', '/binance/create-order', '/api/binance/create-order'], async (req, res) => {
  try {
    const b = pick(req.body, {});
    const numId = pick(b.numericId, b.userNumericId, '100000');
    const orderRef = 'BNB_' + numId + '_' + Date.now();
    const od = {
      orderRef,
      uid: pick(b.userUid, b.uid),
      numericId: String(numId),
      coins: parseInt(String(pick(b.coins, '0')), 10),
      usdAmount: parseFloat(String(pick(b.usdAmount, b.amount, '0'))),
      binancePayId: PAY_ID,
      status: 'PENDING',
      createdAt: new Date().toISOString()
    };
    mem.set(orderRef, od);
    if (db) await db.collection('binance_orders').doc(orderRef).set(Object.assign({}, od, { timestamp: FV.serverTimestamp() }));
    res.json({ success: true, orderRef, binancePayId: PAY_ID, status: 'PENDING' });
  } catch (e) { res.status(500).json({ success: false, error: e.message }); }
});

app.post(['/verify-payment', '/api/verify-payment', '/binance/verify', '/api/binance/verify', '/verify-order', '/api/verify-order'], async (req, res) => {
  try {
    const ref = pick(pick(req.body, {}).orderRef);
    let od = mem.get(ref);
    if (db && ref) {
      const s = await db.collection('binance_orders').doc(ref).get();
      if (s.exists) od = s.data();
    }
    if (!od) return res.status(404).json({ success: false, message: 'Order not found.' });
    if (['PAID', 'APPROVED'].indexOf(od.status) !== -1) return res.json({ success: true, verified: true, coinsAdded: od.coins });
    res.status(400).json({ success: false, verified: false, message: 'Pending confirmation.' });
  } catch (e) { res.status(500).json({ success: false, message: e.message }); }
});

app.get('/api/admin/overview', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const [uS, bS, sS, wS, aS, dtStatsSnap, trS, exS, rmS, gmS] = await Promise.all([
      db.collection('users').limit(300).get(),
      db.collection('binance_orders').limit(150).get(),
      db.collection('coin_recharges').limit(150).get(),
      db.collection('withdraw_requests').limit(150).get(),
      db.collection('agencies').limit(150).get(),
      db.collection('games').doc('dragon_tiger_stats').get(),
      db.collection('coin_transfers').limit(100).get().catch(() => ({ docs: [] })),
      db.collection('point_exchanges').limit(100).get().catch(() => ({ docs: [] })),
      db.collection('rooms').limit(100).get().catch(() => ({ docs: [] })),
      db.collection('game_square_winners').limit(100).get().catch(() => ({ docs: [] }))
    ]);

    let rev = 0, coins = 0, pts = 0;
    const users = [], userOrders = [], sellerOrders = [], withdrawals = [], agencies = [], activities = [];

    uS.forEach(doc => {
      const d = doc.data() || {};
      const c = Number(pick(d.coins, 0)) || 0;
      const p = Number(pick(d.points, 0)) || 0;
      coins += c;
      pts += p;
      const hostLevel = Number(pick(d.hostLevel, d.hostLv, 1)) || 1;
      const isAgent = d.isAgent === true || d.isCoinSeller === true || String(pick(d.ownedAgencyId, d.agencyId, '')).trim().length > 0;
      let agentLevel = Number(pick(d.agentLevel, d.sellerLevelNum, 0)) || 0;
      const lvlTxt = String(pick(d.sellerLevel, '')).toLowerCase();
      if (!agentLevel) {
        if (lvlTxt.includes('senior')) agentLevel = 3;
        else if (lvlTxt.includes('standard')) agentLevel = 2;
        else if (isAgent) agentLevel = 1;
      }
      users.push(Object.assign({
        uid: doc.id,
        hostLevel,
        agentLevel,
        sellerLevel: pick(d.sellerLevel, agentLevel >= 3 ? 'Senior Seller' : agentLevel === 2 ? 'Standard Seller' : agentLevel === 1 ? 'Beginner Seller' : 'None'),
        isAgent,
        isHost: d.isHost === true || hostLevel > 1 || p > 0
      }, d));
    });

    bS.forEach(doc => {
      const d = doc.data() || {};
      const usd = Number(pick(d.usdAmount, 0)) || 0;
      if (['PAID', 'APPROVED'].indexOf(d.status) !== -1) rev += usd;
      userOrders.push(Object.assign({ id: doc.id }, d));
      activities.push({
        cat: 'ORDER',
        actor: 'User ID ' + pick(d.numericId, d.uid, '-'),
        target: 'Ref ' + pick(d.orderRef, doc.id),
        val: '+' + Number(pick(d.coins, 0)) + ' Coins ($' + usd + ')',
        status: pick(d.status, 'PENDING'),
        time: fmtTs(d.timestamp || d.createdAt)
      });
    });

    sS.forEach(doc => {
      const d = doc.data() || {};
      const usd = Number(pick(d.usdAmount, 0)) || 0;
      if (['PAID', 'APPROVED', 'VERIFIED_SUCCESS'].indexOf(d.status) !== -1) rev += usd;
      sellerOrders.push(Object.assign({ id: doc.id }, d));
      activities.push({
        cat: 'ORDER',
        actor: 'Seller ' + pick(d.sellerName, d.sellerNumericId, '-'),
        target: pick(d.paymentMethod, 'Binance'),
        val: '+' + Number(pick(d.coins, 0)) + ' Coins ($' + usd + ')',
        status: pick(d.status, 'PENDING'),
        time: fmtTs(d.timestamp || d.createdAt)
      });
    });

    wS.forEach(doc => {
      const d = doc.data() || {};
      withdrawals.push(Object.assign({ id: doc.id }, d));
      activities.push({
        cat: 'WITHDRAW',
        actor: pick(d.userName, d.userNumericId, 'Host'),
        target: pick(d.method, '') + ' / ' + pick(d.account, ''),
        val: Number(pick(d.points, 0)) + ' Pts ($' + Number(pick(d.usdAmount, 0)) + ')',
        status: pick(d.status, 'PENDING'),
        time: fmtTs(d.createdAt || d.timestamp)
      });
    });

    aS.forEach(doc => {
      const d = doc.data() || {};
      agencies.push(Object.assign({
        id: doc.id,
        centerLevel: Number(pick(d.centerLevel, d.level, 1)) || 1
      }, d));
    });

    trS.forEach(doc => {
      const d = doc.data() || {};
      activities.push({
        cat: 'TRANSFER',
        actor: pick(d.sellerName, d.sellerNumericId, d.sellerUid, '-'),
        target: 'To ID ' + pick(d.receiverId, d.receiverUid, '-'),
        val: Number(pick(d.coins, 0)) + ' Coins',
        status: pick(d.salesMethod, 'TRANSFER'),
        time: fmtTs(d.timestamp || d.createdAt)
      });
    });

    exS.forEach(doc => {
      const d = doc.data() || {};
      activities.push({
        cat: 'EXCHANGE',
        actor: pick(d.uid, 'Agent'),
        target: 'Points -> Coins',
        val: '+' + Number(pick(d.coinsAdded, 0)) + ' Coins (-' + Number(pick(d.pointsDeducted, 0)) + ' Pts)',
        status: pick(d.rate, 'EXCHANGED'),
        time: fmtTs(d.timestamp || d.createdAt)
      });
    });

    rmS.forEach(doc => {
      const d = doc.data() || {};
      activities.push({
        cat: 'ROOM',
        actor: pick(d.ownerName, d.hostName, doc.id),
        target: pick(d.roomName, d.title, doc.id),
        val: 'Seats: ' + (Array.isArray(d.seats) ? d.seats.filter(Boolean).length : 0),
        status: 'ACTIVE',
        time: fmtTs(d.updatedAt || d.createdAt)
      });
    });

    gmS.forEach(doc => {
      const d = doc.data() || {};
      activities.push({
        cat: 'GAME',
        actor: pick(d.name, d.uid, 'Player'),
        target: pick(d.gameTitle, d.gameId, 'Game'),
        val: String(pick(d.mult, d.wonAmount, '')),
        status: 'WIN',
        time: fmtTs(d.createdAt || d.timestamp)
      });
    });

    activities.sort((a, b) => String(b.time || '').localeCompare(String(a.time || '')));
    const dtNetProfit = dtStatsSnap.exists ? Number(pick(dtStatsSnap.data().netProfit, 0)) : 0;

    res.json({
      stats: {
        totalRevenueUsd: rev,
        totalUserCoins: coins,
        totalUnpaidPoints: pts,
        totalUsers: users.length,
        totalAgencies: agencies.length,
        totalActivities: activities.length,
        dtNetProfit
      },
      userOrders,
      sellerOrders,
      withdrawals,
      users,
      agencies,
      activities: activities.slice(0, 200)
    });
  } catch (e) { res.status(500).json({ error: e.message }); }
});

app.post('/api/admin/reset-all', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const cols = ['users', 'agencies', 'binance_orders', 'coin_recharges', 'withdraw_requests'];
    const snaps = await Promise.all(cols.map(c => db.collection(c).get()));
    const refs = [];
    snaps.forEach(s => s.forEach(doc => refs.push(doc.ref)));
    for (let i = 0; i < refs.length; i += 400) {
      const b = db.batch();
      refs.slice(i, i + 400).forEach(r => b.delete(r));
      await b.commit();
    }
    mem.clear();
    res.json({ success: true });
  } catch (e) { res.status(500).json({ error: e.message }); }
});

app.post('/api/admin/user-order', async (req, res) => {
  const { orderRef, action } = pick(req.body, {});
  const ref = db.collection('binance_orders').doc(orderRef);
  const od = (await ref.get()).data();
  if (action === 'APPROVE') {
    let uid = pick(od.uid);
    if (!uid && od.numericId) { const q = await db.collection('users').where('numericId', '==', Number(od.numericId)).limit(1).get(); if (!q.empty) uid = q.docs[0].id; }
    const b = db.batch(); b.update(ref, { status: 'PAID' });
    if (uid) b.set(db.collection('users').doc(uid), { coins: FV.increment(Number(pick(od.coins, 0))) }, { merge: true });
    await b.commit();
  } else { await ref.update({ status: 'REJECTED' }); }
  res.json({ success: true });
});

app.post('/api/admin/seller-order', async (req, res) => {
  const { orderRef, action } = pick(req.body, {});
  const ref = db.collection('coin_recharges').doc(orderRef);
  const od = (await ref.get()).data();
  if (action === 'APPROVE') {
    const b = db.batch(); b.update(ref, { status: 'PAID' });
    if (od.uid) b.set(db.collection('users').doc(od.uid), { coins: FV.increment(Number(pick(od.coins, 0))) }, { merge: true });
    await b.commit();
  } else { await ref.update({ status: 'REJECTED' }); }
  res.json({ success: true });
});

app.post('/api/admin/withdrawal', async (req, res) => {
  const { requestId, action } = pick(req.body, {});
  const ref = db.collection('withdraw_requests').doc(requestId);
  const wd = (await ref.get()).data();
  if (action === 'PAID') { await ref.update({ status: 'PAID' }); }
  else {
    const b = db.batch(); b.update(ref, { status: 'REJECTED' });
    const uid = pick(wd.userUid, wd.uid);
    if (uid) b.update(db.collection('users').doc(uid), { points: FV.increment(Number(pick(wd.points, 0))) });
    await b.commit();
  }
  res.json({ success: true });
});

app.post('/api/admin/user-control', async (req, res) => {
  const b = pick(req.body, {});
  if (!b.uid) return res.status(400).json({ error: 'uid required' });
  const ref = db.collection('users').doc(String(b.uid));
  const snap = await ref.get();
  const d = snap.exists ? (snap.data() || {}) : {};
  const up = {};
  if (typeof b.addCoins === 'number') up.coins = FV.increment(b.addCoins);
  if (b.toggleFace) up.isFaceVerified = !d.isFaceVerified;
  if (b.toggleBan) up.isBanned = !d.isBanned;
  if (b.hostLevel !== undefined && !isNaN(Number(b.hostLevel))) {
    up.hostLevel = Math.max(1, Number(b.hostLevel));
    up.isHost = b.isHost !== undefined ? Boolean(b.isHost) : Number(b.hostLevel) > 1;
  }
  if (b.agentLevel !== undefined && !isNaN(Number(b.agentLevel))) {
    const lv = Math.max(0, Number(b.agentLevel));
    up.agentLevel = lv;
    up.sellerLevelNum = b.sellerLevelNum !== undefined ? Number(b.sellerLevelNum) : lv;
    up.sellerLevel = b.sellerLevel || (lv >= 3 ? 'Senior Seller' : lv === 2 ? 'Standard Seller' : lv === 1 ? 'Beginner Seller' : 'None');
    up.isAgent = b.isAgent !== undefined ? Boolean(b.isAgent) : lv > 0;
    up.isCoinSeller = b.isCoinSeller !== undefined ? Boolean(b.isCoinSeller) : lv > 0;
  }
  await ref.set(up, { merge: true });
  res.json({ success: true });
});

app.post('/api/admin/update-agency', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const { agencyId, centerLevel, level, commissionRate } = pick(req.body, {});
    const cleanAid = String(pick(agencyId, '')).trim();
    if (!cleanAid) return res.status(400).json({ error: 'Agency ID is required' });
    const patch = { updatedAt: FV.serverTimestamp() };
    const lv = Number(pick(centerLevel, level, 0));
    if (lv > 0) {
      patch.centerLevel = lv;
      patch.level = lv;
    }
    if (commissionRate !== undefined) patch.commissionRate = commissionRate;
    await db.collection('agencies').doc(cleanAid).set(patch, { merge: true });
    res.json({ success: true });
  } catch (e) { res.status(500).json({ error: e.message }); }
});

// ============================================================================
// COMPLETE AGENCY MANAGEMENT ENDPOINTS
// ============================================================================
async function findUserByNumericOrUid(numId, uid) {
  if (uid) {
    const uDoc = await db.collection('users').doc(String(uid).trim()).get();
    if (uDoc.exists) return { uid: uDoc.id, data: uDoc.data() };
  }
  const n = Number(numId);
  if (n > 0) {
    const q = await db.collection('users').where('numericId', '==', n).limit(1).get();
    if (!q.empty) return { uid: q.docs[0].id, data: q.docs[0].data() };
  }
  return null;
}

app.post('/api/admin/create-agency', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const { agencyId, agencyName, ownerNumericId, ownerUid, centerLevel, level } = pick(req.body, {});
    const cleanAid = String(pick(agencyId, '')).trim();
    if (!cleanAid) return res.status(400).json({ error: 'Agency ID is required' });

    const ownerUser = await findUserByNumericOrUid(ownerNumericId, ownerUid);
    const resolvedOwnerUid = ownerUser ? ownerUser.uid : String(pick(ownerUid, '')).trim();
    const resolvedOwnerNumId = ownerUser ? Number(pick(ownerUser.data.numericId, ownerNumericId, 0)) : Number(pick(ownerNumericId, 0));
    const resolvedOwnerName = ownerUser ? String(pick(ownerUser.data.name, ownerUser.data.nickname, 'Agent')) : 'Agent';

    const batch = db.batch();
    const agPatch = {
      agencyId: cleanAid,
      status: 'APPROVED',
      updatedAt: FV.serverTimestamp()
    };
    if (agencyName) agPatch.name = String(agencyName).trim();
    if (resolvedOwnerUid) agPatch.ownerUid = resolvedOwnerUid;
    if (resolvedOwnerNumId) agPatch.ownerNumericId = resolvedOwnerNumId;
    if (resolvedOwnerName) agPatch.ownerName = resolvedOwnerName;
    const lv = Number(pick(centerLevel, level, 0));
    if (lv > 0) { agPatch.centerLevel = lv; agPatch.level = lv; }

    batch.set(db.collection('agencies').doc(cleanAid), agPatch, { merge: true });

    if (resolvedOwnerUid) {
      batch.set(db.collection('users').doc(resolvedOwnerUid), {
        isAgent: true,
        role: 'agent',
        ownedAgencyId: cleanAid
      }, { merge: true });
    }

    await batch.commit();
    res.json({ success: true });
  } catch (e) { res.status(500).json({ error: e.message }); }
});

app.post('/api/admin/transfer-agency', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const { agencyId, newOwnerNumericId } = pick(req.body, {});
    const cleanAid = String(pick(agencyId, '')).trim();
    const newNum = Number(pick(newOwnerNumericId, 0));

    if (!cleanAid) return res.status(400).json({ error: 'Agency ID is required' });
    if ((!newNum ? true : isNaN(newNum))) return res.status(400).json({ error: 'Valid New Owner Numeric ID is required' });

    const agRef = db.collection('agencies').doc(cleanAid);
    const agSnap = await agRef.get();
    if (!agSnap.exists) return res.status(404).json({ error: 'Agency "' + cleanAid + '" not found' });

    const agData = agSnap.data();
    const newOwner = await findUserByNumericOrUid(newNum, '');
    if (!newOwner) return res.status(404).json({ error: 'No user found with ID ' + newNum });

    const oldOwnerUid = String(pick(agData.ownerUid, '')).trim();
    const newOwnerUid = newOwner.uid;
    const newOwnerName = String(pick(newOwner.data.name, newOwner.data.nickname, 'Agent'));

    const batch = db.batch();
    if (oldOwnerUid && oldOwnerUid !== newOwnerUid) {
      batch.set(db.collection('users').doc(oldOwnerUid), {
        isAgent: false,
        role: 'user',
        ownedAgencyId: FV.delete()
      }, { merge: true });
    }
    batch.set(db.collection('users').doc(newOwnerUid), {
      isAgent: true,
      role: 'agent',
      ownedAgencyId: cleanAid
    }, { merge: true });
    batch.set(agRef, {
      ownerUid: newOwnerUid,
      ownerNumericId: newNum,
      ownerName: newOwnerName,
      status: 'APPROVED',
      transferredAt: FV.serverTimestamp()
    }, { merge: true });

    await batch.commit();
    res.json({
      success: true,
      message: 'Agency "' + pick(agData.name, cleanAid) + '" transferred to ' + newOwnerName + ' (ID: ' + newNum + ')!'
    });
  } catch (e) { res.status(500).json({ error: e.message }); }
});

app.post('/api/admin/respond-agency', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const { agencyId, approve } = pick(req.body, {});
    const cleanAid = String(pick(agencyId, '')).trim();
    const agRef = db.collection('agencies').doc(cleanAid);
    const agSnap = await agRef.get();
    if (!agSnap.exists) return res.status(404).json({ error: 'Agency not found' });

    const agData = agSnap.data();
    const ownerUser = await findUserByNumericOrUid(agData.ownerNumericId, agData.ownerUid);
    const batch = db.batch();

    if (approve) {
      batch.update(agRef, { status: 'APPROVED', approvedAt: FV.serverTimestamp() });
      if (ownerUser) {
        batch.set(db.collection('users').doc(ownerUser.uid), {
          isAgent: true,
          role: 'agent',
          ownedAgencyId: cleanAid
        }, { merge: true });
      }
    } else {
      batch.update(agRef, { status: 'REJECTED', rejectedAt: FV.serverTimestamp() });
    }

    await batch.commit();
    res.json({ success: true });
  } catch (e) { res.status(500).json({ error: e.message }); }
});

app.post('/api/admin/remove-agency', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const { agencyId, ownerUid } = pick(req.body, {});
    const cleanAid = String(pick(agencyId, '')).trim();
    const batch = db.batch();

    let resolvedUid = String(pick(ownerUid, '')).trim();
    if (cleanAid) {
      const agRef = db.collection('agencies').doc(cleanAid);
      const agSnap = await agRef.get();
      if (agSnap.exists) {
        if (!resolvedUid) resolvedUid = String(pick(agSnap.data().ownerUid, '')).trim();
        batch.update(agRef, { status: 'SUSPENDED' });
      }
    }

    if (resolvedUid) {
      batch.set(db.collection('users').doc(resolvedUid), {
        isAgent: false,
        role: 'user',
        ownedAgencyId: FV.delete()
      }, { merge: true });
    }

    await batch.commit();
    res.json({ success: true });
  } catch (e) { res.status(500).json({ error: e.message }); }
});

app.post('/api/admin/delete-agency', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const { agencyId } = pick(req.body, {});
    const cleanAid = String(pick(agencyId, '')).trim();
    const agRef = db.collection('agencies').doc(cleanAid);
    const agSnap = await agRef.get();
    const batch = db.batch();

    if (agSnap.exists) {
      const ownerUid = String(pick(agSnap.data().ownerUid, '')).trim();
      if (ownerUid) {
        batch.set(db.collection('users').doc(ownerUid), {
          isAgent: false,
          role: 'user',
          ownedAgencyId: FV.delete()
        }, { merge: true });
      }
      batch.delete(agRef);
    }

    await batch.commit();
    res.json({ success: true });
  } catch (e) { res.status(500).json({ error: e.message }); }
});

app.post('/api/admin/delete-user', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const { uid } = pick(req.body, {});
    if (!uid) return res.status(400).json({ error: 'Missing UID' });
    await db.collection('users').doc(String(uid).trim()).delete();
    res.json({ success: true });
  } catch (e) { res.status(500).json({ error: e.message }); }
});

app.listen(pick(process.env.PORT, 3000), () => {
  console.log('NILE Live Server running');
  ensureDtLoopRunning();
});
