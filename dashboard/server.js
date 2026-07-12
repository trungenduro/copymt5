require('dotenv').config();
const express = require('express');
const fs = require('fs/promises');
const path = require('path');
const crypto = require('crypto');

const PORT = process.env.PORT || 3003;
const COMMON_DIR = process.env.COPYTRADE_DIR ||
  path.join(process.env.APPDATA || '', 'MetaQuotes', 'Terminal', 'Common', 'Files', 'CopyTrade');

const STALE_MS = 10000; // qua 10s khong thay EA cap nhat file -> coi la offline
const ID_RE = /^[A-Za-z0-9]+$/;
const POS_TYPE = { 0: 'BUY', 1: 'SELL' };

const DASHBOARD_USER = process.env.DASHBOARD_USER || '';
const DASHBOARD_PASS = process.env.DASHBOARD_PASS || '';

const app = express();

// Bat buoc dang nhap (HTTP Basic Auth) vi dashboard co the dong lenh / doi ty le -
// khong duoc de mo cong khai khong xac thuc, dac biet khi da noi qua Cloudflare Tunnel ra Internet.
function safeEqual(a, b) {
  const bufA = Buffer.from(a || '');
  const bufB = Buffer.from(b || '');
  if (bufA.length !== bufB.length) return false;
  return crypto.timingSafeEqual(bufA, bufB);
}

if (DASHBOARD_USER && DASHBOARD_PASS) {
  app.use((req, res, next) => {
    const header = req.headers.authorization || '';
    const [scheme, encoded] = header.split(' ');
    if (scheme === 'Basic' && encoded) {
      const [user, pass] = Buffer.from(encoded, 'base64').toString('utf8').split(':');
      if (safeEqual(user, DASHBOARD_USER) && safeEqual(pass, DASHBOARD_PASS)) {
        return next();
      }
    }
    res.set('WWW-Authenticate', 'Basic realm="CopyTrade Dashboard"');
    res.status(401).send('Yeu cau dang nhap');
  });
} else {
  console.warn('CANH BAO: chua dat DASHBOARD_USER/DASHBOARD_PASS trong .env - dashboard dang KHONG co xac thuc!');
}

app.use(express.json());
// no-cache (khong phai no-store): van cho trinh duyet/Cloudflare giu ban cache nhung
// bat buoc revalidate (ETag) moi lan, tranh hien du lieu/giao dien cu sau khi cap nhat code.
app.use(express.static(path.join(__dirname, 'public'), {
  etag: true,
  lastModified: true,
  setHeaders: (res) => res.set('Cache-Control', 'no-cache'),
}));

//--- Helpers -----------------------------------------------------------

async function listFiles() {
  try {
    return await fs.readdir(COMMON_DIR);
  } catch (err) {
    if (err.code === 'ENOENT') return [];
    throw err;
  }
}

async function readTextFile(filePath) {
  try {
    return await fs.readFile(filePath, 'utf8');
  } catch (err) {
    if (err.code === 'ENOENT') return null;
    throw err;
  }
}

async function writeFileAtomic(finalPath, content) {
  await fs.mkdir(COMMON_DIR, { recursive: true });
  const tmpPath = finalPath + '.web.tmp';
  await fs.writeFile(tmpPath, content, 'utf8');
  await fs.rename(tmpPath, finalPath);
}

function parseLines(content) {
  return content.split(/\r?\n/).map((l) => l.trim()).filter((l) => l.length > 0);
}

function validIds(req, res, next) {
  const { masterId, slaveId } = req.params;
  if (!ID_RE.test(masterId) || (slaveId !== undefined && !ID_RE.test(slaveId))) {
    return res.status(400).json({ error: 'MasterID/SlaveID khong hop le (chi cho phep chu/so)' });
  }
  next();
}

//--- Doc du lieu tu file EA ghi ra --------------------------------------

async function loadMaster(masterId) {
  const content = await readTextFile(path.join(COMMON_DIR, `${masterId}_signal.csv`));
  if (content === null) return null;

  let accountLogin = null;
  let balance = 0;
  let equity = 0;
  let dailyPL = 0;
  let updatedAt = 0;
  const positions = [];

  for (const line of parseLines(content)) {
    const parts = line.split(';');
    if (parts[0] === 'HEADER' && parts.length >= 7) {
      accountLogin = parts[2];
      balance = parseFloat(parts[3]);
      equity = parseFloat(parts[4]);
      dailyPL = parseFloat(parts[5]);
      updatedAt = parseInt(parts[6], 10) * 1000;
    } else if (parts[0] === 'POS' && parts.length >= 11) {
      positions.push({
        ticket: parts[1],
        symbol: parts[2],
        type: POS_TYPE[parts[3]] || parts[3],
        volume: parseFloat(parts[4]),
        price: parseFloat(parts[5]),
        sl: parseFloat(parts[6]),
        tp: parseFloat(parts[7]),
        magic: parts[8],
        comment: parts[9],
        profit: parseFloat(parts[10]),
      });
    }
  }

  const floatingPL = positions.reduce((sum, p) => sum + (Number.isFinite(p.profit) ? p.profit : 0), 0);

  return {
    masterId,
    accountLogin,
    balance,
    equity,
    floatingPL,
    dailyPL,
    updatedAt,
    online: updatedAt > 0 && Date.now() - updatedAt < STALE_MS,
    positions,
  };
}

async function loadSlave(masterId, slaveId) {
  const content = await readTextFile(path.join(COMMON_DIR, `${masterId}_${slaveId}_status.csv`));
  if (content === null) return null;

  let accountLogin = null;
  let balance = 0;
  let equity = 0;
  let dailyPL = 0;
  let ratio = 1;
  let paused = false;
  let updatedAt = 0;
  const positions = [];

  for (const line of parseLines(content)) {
    const parts = line.split(';');
    if (parts[0] === 'HEADER' && parts.length >= 10) {
      accountLogin = parts[3];
      balance = parseFloat(parts[4]);
      equity = parseFloat(parts[5]);
      dailyPL = parseFloat(parts[6]);
      ratio = parseFloat(parts[7]);
      paused = parts[8] === '1';
      updatedAt = parseInt(parts[9], 10) * 1000;
    } else if (parts[0] === 'POS' && parts.length >= 11) {
      positions.push({
        ticket: parts[1],
        masterTicket: parts[2],
        symbol: parts[3],
        type: POS_TYPE[parts[4]] || parts[4],
        volume: parseFloat(parts[5]),
        price: parseFloat(parts[6]),
        sl: parseFloat(parts[7]),
        tp: parseFloat(parts[8]),
        profit: parseFloat(parts[9]),
        comment: parts[10],
      });
    }
  }

  const floatingPL = positions.reduce((sum, p) => sum + (Number.isFinite(p.profit) ? p.profit : 0), 0);

  return {
    masterId,
    slaveId,
    accountLogin,
    balance,
    equity,
    floatingPL,
    dailyPL,
    ratio,
    paused,
    updatedAt,
    online: updatedAt > 0 && Date.now() - updatedAt < STALE_MS,
    positions,
  };
}

async function discoverIds() {
  const files = await listFiles();
  const masterIds = new Set();
  const slavePairs = [];

  for (const f of files) {
    let m = f.match(/^([A-Za-z0-9]+)_signal\.csv$/);
    if (m) {
      masterIds.add(m[1]);
      continue;
    }
    m = f.match(/^([A-Za-z0-9]+)_([A-Za-z0-9]+)_status\.csv$/);
    if (m) {
      masterIds.add(m[1]);
      slavePairs.push([m[1], m[2]]);
    }
  }
  return { masterIds: [...masterIds], slavePairs };
}

//--- REST API ------------------------------------------------------------

app.get('/api/state', async (req, res, next) => {
  try {
    const { masterIds, slavePairs } = await discoverIds();
    const masters = (await Promise.all(masterIds.map(loadMaster))).filter(Boolean);
    const slaves = (await Promise.all(slavePairs.map(([mid, sid]) => loadSlave(mid, sid)))).filter(Boolean);
    res.json({ commonDir: COMMON_DIR, serverTime: Date.now(), masters, slaves });
  } catch (err) {
    next(err);
  }
});

app.post('/api/slave/:masterId/:slaveId/config', validIds, async (req, res, next) => {
  try {
    const { masterId, slaveId } = req.params;
    const ratio = Number(req.body.ratio);
    const paused = !!req.body.paused;

    if (!Number.isFinite(ratio) || ratio <= 0) {
      return res.status(400).json({ error: 'ratio phai la so > 0' });
    }

    const content = `ratio=${ratio}\r\npaused=${paused ? 1 : 0}\r\n`;
    await writeFileAtomic(path.join(COMMON_DIR, `${masterId}_${slaveId}_config.txt`), content);
    res.json({ ok: true });
  } catch (err) {
    next(err);
  }
});

app.post('/api/slave/:masterId/:slaveId/close-all', validIds, async (req, res, next) => {
  try {
    const { masterId, slaveId } = req.params;

    // Dong tat ca ma khong tam dung se bi Slave mo lai ngay o tick ke tiep neu Master
    // van con vi the do (Slave chi dang "mirror" trang thai cua Master). Vi vay "Dong
    // tat ca" luon di kem tam dung copy, nguoi dung bam "Tiep tuc copy" khi muon copy lai.
    const current = await loadSlave(masterId, slaveId);
    const ratio = current && Number.isFinite(current.ratio) && current.ratio > 0 ? current.ratio : 1;
    await writeFileAtomic(
      path.join(COMMON_DIR, `${masterId}_${slaveId}_config.txt`),
      `ratio=${ratio}\r\npaused=1\r\n`
    );

    await writeFileAtomic(
      path.join(COMMON_DIR, `${masterId}_${slaveId}_cmd.txt`),
      `CLOSE_ALL;${Date.now()}\r\n`
    );
    res.json({ ok: true, paused: true });
  } catch (err) {
    next(err);
  }
});

app.post('/api/master/:masterId/close-all', validIds, async (req, res, next) => {
  try {
    const { masterId } = req.params;
    await writeFileAtomic(
      path.join(COMMON_DIR, `${masterId}_master_cmd.txt`),
      `CLOSE_ALL;${Date.now()}\r\n`
    );
    res.json({ ok: true });
  } catch (err) {
    next(err);
  }
});

app.use((err, req, res, _next) => {
  console.error(err);
  res.status(500).json({ error: 'Loi server: ' + err.message });
});

app.listen(PORT, () => {
  console.log(`MT5 CopyTrade Dashboard dang chay tai http://localhost:${PORT}`);
  console.log(`Doc du lieu tu: ${COMMON_DIR}`);
});
