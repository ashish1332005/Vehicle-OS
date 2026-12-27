// Always compute dates in IST (Asia/Kolkata, UTC+5:30) so Render UTC servers never shift dates
function nowIST() {
  const now = new Date();
  const istOffsetMs = 5.5 * 60 * 60 * 1000;
  return new Date(now.getTime() + now.getTimezoneOffset() * 60000 + istOffsetMs);
}

export function todayStr() {
  const d = nowIST();
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

export function currentMonthStr() {
  const d = nowIST();
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  return `${y}-${m}`;
}

export function formatMinutesToHHMM(totalMinutes) {
  const mins = Math.max(0, Math.round(Number(totalMinutes) || 0));
  const h = Math.floor(mins / 60);
  const m = mins % 60;
  return `${h} घंटे ${m} मिनट`;
}

export function calculatePerMinuteAmount(totalMinutes, hourlyRate) {
  const mins = Math.max(0, Math.round(Number(totalMinutes) || 0));
  if (mins === 0) return 0;
  return Math.round((mins * (Number(hourlyRate) || 0)) / 60);
}

export function getMonthRange(monthStr) {
  const target = monthStr || currentMonthStr();
  const [yStr, mStr] = target.split('-');
  const y = Number(yStr);
  const m = Number(mStr);
  const lastDay = new Date(y, m, 0).getDate();
  return {
    month: target,
    start: `${target}-01`,
    end: `${target}-${String(lastDay).padStart(2, '0')}`,
    daysInMonth: lastDay,
  };
}

export function daysUntil(dateStr) {
  if (!dateStr) return null;
  const target = new Date(dateStr + 'T00:00:00');
  if (Number.isNaN(target.getTime())) return null;
  const today = new Date(todayStr() + 'T00:00:00');
  return Math.round((target - today) / (1000 * 60 * 60 * 24));
}

export function round2(val) {
  return Math.round((Number(val) || 0) * 100) / 100;
}

export function groupByDate(rows, dateField = 'date') {
  const map = new Map();
  for (const row of rows) {
    const key = row[dateField] || 'unknown';
    if (!map.has(key)) {
      map.set(key, { date: key, count: 0, totalAmount: 0, items: [] });
    }
    const bucket = map.get(key);
    bucket.count += 1;
    bucket.totalAmount = round2(bucket.totalAmount + Number(row.totalAmount ?? row.amount ?? 0));
    bucket.items.push(row);
  }
  return Array.from(map.values()).sort((a, b) => (a.date < b.date ? 1 : -1));
}

export function normalizePhoneForWhatsApp(mobile) {
  if (!mobile) return '';
  const digits = String(mobile).replace(/\D/g, '');
  if (digits.length === 10) return `91${digits}`;
  return digits;
}

export function buildUpiLink({ upiId, name, amount, note }) {
  const cleanUpi = String(upiId || '').trim();
  const cleanName = encodeURIComponent(String(name || 'Vehicle OS').trim());
  const safeAsciiNote = String(note || 'JCB Bill')
    .replace(/[^\x20-\x7E]/g, '')
    .trim()
    .slice(0, 50) || 'JCB Bill';
  const parts = [
    `pa=${cleanUpi}`,
    `pn=${cleanName}`,
    'cu=INR',
  ];
  if (amount && Number(amount) > 0) {
    parts.push(`am=${round2(amount)}`);
  }
  parts.push(`tn=${encodeURIComponent(safeAsciiNote)}`);
  return `upi://pay?${parts.join('&')}`;
}

export function safeNumber(val, fallback = 0) {
  const n = Number(val);
  return Number.isFinite(n) ? n : fallback;
}
