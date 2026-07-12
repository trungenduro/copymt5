const POLL_MS = 2000;
let skipRender = false; // tam dung re-render khi dang go so trong o ty le, tranh mat con tro/focus

const mastersEl = document.getElementById('masters');
const slavesEl = document.getElementById('slaves');
const connStatusEl = document.getElementById('connStatus');
const clockEl = document.getElementById('clock');
const toastEl = document.getElementById('toast');

document.addEventListener('focusin', (e) => {
  if (e.target.matches('.ratio-input')) skipRender = true;
});
document.addEventListener('focusout', (e) => {
  if (e.target.matches('.ratio-input')) skipRender = false;
});

function escapeHtml(str) {
  return String(str ?? '').replace(/[&<>"']/g, (c) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  }[c]));
}

function fmtNum(n, digits = 2) {
  return Number.isFinite(n) ? n.toFixed(digits) : '-';
}

function fmtAgo(ts) {
  if (!ts) return 'chua co du lieu';
  const sec = Math.max(0, Math.round((Date.now() - ts) / 1000));
  if (sec < 60) return `${sec}s truoc`;
  return `${Math.round(sec / 60)}p truoc`;
}

function showToast(message, isError = false) {
  toastEl.textContent = message;
  toastEl.className = 'toast show' + (isError ? ' error' : '');
  clearTimeout(showToast._t);
  showToast._t = setTimeout(() => { toastEl.className = 'toast'; }, 3000);
}

async function api(path, options) {
  const res = await fetch(path, {
    headers: { 'Content-Type': 'application/json' },
    ...options,
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(data.error || `Loi HTTP ${res.status}`);
  return data;
}

function positionsTable(rows, kind) {
  if (!rows.length) return '<div class="empty-hint">Khong co vi tri nao dang mo.</div>';

  const head = kind === 'master'
    ? '<tr><th>Ticket</th><th>Symbol</th><th>Loai</th><th>Volume</th><th>Gia mo</th><th>SL</th><th>TP</th><th>Loi nhuan</th></tr>'
    : '<tr><th>Ticket</th><th>Master#</th><th>Symbol</th><th>Loai</th><th>Volume</th><th>Gia mo</th><th>SL</th><th>TP</th><th>Loi nhuan</th></tr>';

  const body = rows.map((p) => {
    const typeCls = p.type === 'BUY' ? 'type-buy' : 'type-sell';
    if (kind === 'master') {
      const pnlCls = p.profit > 0 ? 'pnl-pos' : (p.profit < 0 ? 'pnl-neg' : '');
      return `<tr>
        <td>${escapeHtml(p.ticket)}</td>
        <td>${escapeHtml(p.symbol)}</td>
        <td class="${typeCls}">${p.type}</td>
        <td>${fmtNum(p.volume)}</td>
        <td>${fmtNum(p.price, 5)}</td>
        <td>${fmtNum(p.sl, 5)}</td>
        <td>${fmtNum(p.tp, 5)}</td>
        <td class="${pnlCls}">${fmtNum(p.profit)}</td>
      </tr>`;
    }
    const pnlCls = p.profit > 0 ? 'pnl-pos' : (p.profit < 0 ? 'pnl-neg' : '');
    return `<tr>
      <td>${escapeHtml(p.ticket)}</td>
      <td>${escapeHtml(p.masterTicket)}</td>
      <td>${escapeHtml(p.symbol)}</td>
      <td class="${typeCls}">${p.type}</td>
      <td>${fmtNum(p.volume)}</td>
      <td>${fmtNum(p.price, 5)}</td>
      <td>${fmtNum(p.sl, 5)}</td>
      <td>${fmtNum(p.tp, 5)}</td>
      <td class="${pnlCls}">${fmtNum(p.profit)}</td>
    </tr>`;
  }).join('');

  return `<table><thead>${head}</thead><tbody>${body}</tbody></table>`;
}

function renderMasters(masters) {
  if (!masters.length) {
    mastersEl.innerHTML = '<div class="empty-hint">Chua thay Master EA nao ghi tin hieu. Hay chac chan CopyTrade_Master dang chay va bat Algo Trading.</div>';
    return;
  }

  mastersEl.innerHTML = masters.map((m) => {
    const floatCls = m.floatingPL > 0 ? 'pnl-pos' : (m.floatingPL < 0 ? 'pnl-neg' : '');
    const dailyCls = m.dailyPL > 0 ? 'pnl-pos' : (m.dailyPL < 0 ? 'pnl-neg' : '');
    return `
    <div class="card">
      <div class="card-head">
        <div>
          <div class="card-title">Master ${escapeHtml(m.masterId)}</div>
          <div class="card-sub">Tai khoan #${escapeHtml(m.accountLogin || '-')} &middot; cap nhat ${fmtAgo(m.updatedAt)}</div>
        </div>
        <span class="badge ${m.online ? 'badge-online' : 'badge-offline'}">
          <span class="badge-dot"></span>${m.online ? 'Online' : 'Offline'}
        </span>
      </div>
      <div class="stat-row">
        <span>Balance: <b>${fmtNum(m.balance)}</b></span>
        <span>Equity: <b>${fmtNum(m.equity)}</b></span>
        <span>Lai/lo hien tai: <b class="${floatCls}">${fmtNum(m.floatingPL)}</b></span>
        <span>Lai/lo trong ngay: <b class="${dailyCls}">${fmtNum(m.dailyPL)}</b></span>
      </div>
      ${positionsTable(m.positions, 'master')}
      <div class="controls">
        <button class="btn-danger" data-action="master-close-all" data-master="${escapeHtml(m.masterId)}">
          Dong tat ca lenh (Master)
        </button>
      </div>
    </div>
  `;
  }).join('');
}

function renderSlaves(slaves) {
  if (!slaves.length) {
    slavesEl.innerHTML = '<div class="empty-hint">Chua thay Slave EA nao ghi trang thai. Hay chac chan CopyTrade_Slave dang chay va bat Algo Trading.</div>';
    return;
  }

  slavesEl.innerHTML = slaves.map((s) => {
    const key = `${s.masterId}_${s.slaveId}`;
    const statusBadge = !s.online
      ? '<span class="badge badge-offline"><span class="badge-dot"></span>Offline</span>'
      : (s.paused
        ? '<span class="badge badge-paused"><span class="badge-dot"></span>Dang tam dung</span>'
        : '<span class="badge badge-online"><span class="badge-dot"></span>Dang copy</span>');

    return `
    <div class="card">
      <div class="card-head">
        <div>
          <div class="card-title">Slave ${escapeHtml(s.slaveId)} <span style="color:var(--text-dim);font-weight:400;">theo doi ${escapeHtml(s.masterId)}</span></div>
          <div class="card-sub">Tai khoan #${escapeHtml(s.accountLogin || '-')} &middot; cap nhat ${fmtAgo(s.updatedAt)}</div>
        </div>
        ${statusBadge}
      </div>
      <div class="stat-row">
        <span>Balance: <b>${fmtNum(s.balance)}</b></span>
        <span>Equity: <b>${fmtNum(s.equity)}</b></span>
        <span>Lai/lo hien tai: <b class="${s.floatingPL > 0 ? 'pnl-pos' : (s.floatingPL < 0 ? 'pnl-neg' : '')}">${fmtNum(s.floatingPL)}</b></span>
        <span>Lai/lo trong ngay: <b class="${s.dailyPL > 0 ? 'pnl-pos' : (s.dailyPL < 0 ? 'pnl-neg' : '')}">${fmtNum(s.dailyPL)}</b></span>
        <span>So lenh: <b>${s.positions.length}</b></span>
      </div>
      ${positionsTable(s.positions, 'slave')}
      <div class="controls">
        <label style="font-size:12px;color:var(--text-dim);">Ty le copy</label>
        <input type="number" step="0.01" min="0.01" class="ratio-input" id="ratio_${key}" value="${s.ratio}" />
        <button class="btn-primary" data-action="save-ratio" data-master="${escapeHtml(s.masterId)}" data-slave="${escapeHtml(s.slaveId)}">
          Luu ty le
        </button>
        <button data-action="toggle-pause" data-master="${escapeHtml(s.masterId)}" data-slave="${escapeHtml(s.slaveId)}" data-paused="${s.paused ? 1 : 0}">
          ${s.paused ? 'Tiep tuc copy' : 'Tam dung copy'}
        </button>
        <button class="btn-danger" data-action="slave-close-all" data-master="${escapeHtml(s.masterId)}" data-slave="${escapeHtml(s.slaveId)}">
          Dong tat ca lenh
        </button>
      </div>
    </div>`;
  }).join('');
}

async function saveRatio(masterId, slaveId, currentPaused) {
  const input = document.getElementById(`ratio_${masterId}_${slaveId}`);
  const ratio = Number(input.value);
  if (!Number.isFinite(ratio) || ratio <= 0) {
    showToast('Ty le phai la so > 0', true);
    return;
  }
  try {
    await api(`/api/slave/${masterId}/${slaveId}/config`, {
      method: 'POST',
      body: JSON.stringify({ ratio, paused: currentPaused }),
    });
    showToast(`Da luu ty le ${ratio} cho Slave ${slaveId}`);
  } catch (err) {
    showToast(err.message, true);
  }
}

async function togglePause(masterId, slaveId, wasPaused) {
  const input = document.getElementById(`ratio_${masterId}_${slaveId}`);
  const ratio = Number(input ? input.value : 1);
  try {
    await api(`/api/slave/${masterId}/${slaveId}/config`, {
      method: 'POST',
      body: JSON.stringify({ ratio: Number.isFinite(ratio) && ratio > 0 ? ratio : 1, paused: !wasPaused }),
    });
    showToast(wasPaused ? `Da tiep tuc copy cho Slave ${slaveId}` : `Da tam dung copy cho Slave ${slaveId}`);
  } catch (err) {
    showToast(err.message, true);
  }
}

async function slaveCloseAll(masterId, slaveId) {
  if (!confirm(`Dong TAT CA lenh dang mo cua Slave ${slaveId} (theo doi ${masterId})?\n\nSlave se tu dong CHUYEN SANG TAM DUNG COPY de lenh khong bi mo lai ngay sau khi dong. Bam "Tiep tuc copy" khi ban muon copy lai.`)) return;
  try {
    await api(`/api/slave/${masterId}/${slaveId}/close-all`, { method: 'POST' });
    showToast(`Da dong tat ca lenh va tam dung copy cho Slave ${slaveId}`);
  } catch (err) {
    showToast(err.message, true);
  }
}

async function masterCloseAll(masterId) {
  if (!confirm(`Dong TAT CA lenh dang mo tren tai khoan Master ${masterId}? Hanh dong nay khong the hoan tac.`)) return;
  try {
    await api(`/api/master/${masterId}/close-all`, { method: 'POST' });
    showToast(`Da gui lenh dong tat ca cho Master ${masterId}`);
  } catch (err) {
    showToast(err.message, true);
  }
}

document.addEventListener('click', (e) => {
  const btn = e.target.closest('button[data-action]');
  if (!btn) return;
  const { action, master, slave, paused } = btn.dataset;

  if (action === 'save-ratio') saveRatio(master, slave, getPausedState(master, slave));
  if (action === 'toggle-pause') togglePause(master, slave, paused === '1');
  if (action === 'slave-close-all') slaveCloseAll(master, slave);
  if (action === 'master-close-all') masterCloseAll(master);
});

// Giu trang thai paused hien tai (doc tu DOM) de nut "Luu ty le" khong vo tinh doi trang thai pause
function getPausedState(masterId, slaveId) {
  const btn = document.querySelector(`button[data-action="toggle-pause"][data-master="${masterId}"][data-slave="${slaveId}"]`);
  return btn ? btn.dataset.paused === '1' : false;
}

async function poll() {
  try {
    const data = await api('/api/state');
    connStatusEl.className = 'badge badge-online';
    connStatusEl.innerHTML = '<span class="badge-dot"></span>Da ket noi';
    clockEl.textContent = new Date(data.serverTime).toLocaleTimeString('vi-VN');

    if (!skipRender) {
      renderMasters(data.masters);
      renderSlaves(data.slaves);
    }
  } catch (err) {
    connStatusEl.className = 'badge badge-offline';
    connStatusEl.innerHTML = '<span class="badge-dot"></span>Mat ket noi server';
  } finally {
    setTimeout(poll, POLL_MS);
  }
}

poll();
