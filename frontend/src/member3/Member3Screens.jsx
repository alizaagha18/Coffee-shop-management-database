import { useEffect, useState, useCallback } from 'react';
import './member3.css';

const API = (import.meta.env.VITE_API_URL || 'http://localhost:5000') + '/api';

async function call(path, method = 'GET', body) {
  const res = await fetch(API + path, {
    method,
    headers: { 'Content-Type': 'application/json' },
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = await res.json();
  if (!res.ok) throw new Error(data.error || 'Request failed');
  return data;
}

const money = (n) => (n === null || n === undefined ? '-' : Number(n).toLocaleString());
const day = (d) => (d ? String(d).slice(0, 10) : '-');

function Msg({ m }) {
  if (!m) return null;
  return <p className={m.ok ? 'msg ok' : 'msg bad'} role="status">{m.text}</p>;
}

function Grid({ rows }) {
  if (!rows?.length) return <p className="empty">Nothing to show yet.</p>;
  const keys = Object.keys(rows[0]);
  return (
    <div className="scroll"><table>
      <thead><tr>{keys.map((k) => <th key={k}>{k.replace(/_/g, ' ')}</th>)}</tr></thead>
      <tbody>{rows.map((r, i) => (
        <tr key={i}>{keys.map((k) => <td key={k}>{String(r[k] ?? '-').slice(0, 24)}</td>)}</tr>
      ))}</tbody>
    </table></div>
  );
}

function StartOfDay({ user, branchId, onDone }) {
  const [first, setFirst] = useState('');
  const [msg, setMsg] = useState(null);
  const [busy, setBusy] = useState(false);
  const go = async () => {
    setBusy(true); setMsg(null);
    try {
      const r = await call('/start-day', 'POST',
        { branchId, employeeId: user.employee_id, startingBalance: first });
      setMsg({ ok: true, text: r.alreadyOpen
        ? 'Day was already open. Stock sheet checked.'
        : 'Day opened and stock sheet created from yesterday’s leftovers.' });
      onDone?.();
    } catch (e) { setMsg({ text: e.message }); }
    setBusy(false);
  };
  return (
    <section>
      <h2>Start of day</h2>
      <p>Opens today’s cash report and stock sheet. Cashiers can take orders once this is done.</p>
      <label>Starting cash (only for the branch’s very first day)
        <input type="number" value={first} onChange={(e) => setFirst(e.target.value)} placeholder="Leave empty normally" />
      </label>
      <button onClick={go} disabled={busy}>{busy ? 'Opening…' : 'Open the day'}</button>
      <Msg m={msg} />
    </section>
  );
}

function StockSheet({ user, branchId, mode = 'stock' }) {
  const [rows, setRows] = useState([]);
  const [qty, setQty] = useState({});
  const [msg, setMsg] = useState(null);
  const load = useCallback(() =>
    call(`/stock/${branchId}`).then(setRows).catch((e) => setMsg({ text: e.message })), [branchId]);
  useEffect(() => { load(); }, [load]);

  const act = async (path, itemId, extra = {}) => {
    setMsg(null);
    try {
      await call(path, 'POST', { branchId, itemId, employeeId: user.employee_id, ...extra });
      setQty((q) => ({ ...q, [itemId]: '' }));
      await load();
    } catch (e) { setMsg({ text: e.message }); }
  };

  return (
    <section>
      <h2>{mode === 'waste' ? 'Record waste' : 'Stock sheet'}</h2>
      <Msg m={msg} />
      {!rows.length && <p className="empty">No stock sheet for today. Run “Start of day” first.</p>}
      <div className="scroll"><table>
        <thead><tr><th>Item</th><th>Opening</th><th>Sold</th><th>Wasted</th><th>Left</th><th>Status</th><th>Quantity</th><th></th></tr></thead>
        <tbody>{rows.map((r) => {
          const state = r.stock_left <= 0 ? 'out' : r.low_stock ? 'low' : r.available ? 'ok' : 'off';
          return (
            <tr key={r.item_id} className={`row-${state}`}>
              <td>{r.item_name}</td><td>{r.opening}</td><td>{r.sold}</td><td>{r.wasted}</td>
              <td><b>{r.stock_left}</b></td>
              <td>{{ out: 'Sold out', low: 'Low', ok: 'Available', off: 'Switched off' }[state]}</td>
              <td><input className="qty" type="number" min="1" value={qty[r.item_id] || ''}
                onChange={(e) => setQty({ ...qty, [r.item_id]: e.target.value })} /></td>
              <td className="actions">
                {mode === 'stock' ? (<>
                  <button onClick={() => act('/stock/add', r.item_id, { quantity: Number(qty[r.item_id]) })}>Add</button>
                  <button className="ghost" onClick={() => act('/stock/availability', r.item_id, { available: !r.available })}>
                    {r.available ? 'Switch off' : 'Switch on'}</button>
                </>) : (
                  <button onClick={() => act('/stock/waste', r.item_id, { quantity: Number(qty[r.item_id]) })}>Waste</button>
                )}
              </td>
            </tr>
          );
        })}</tbody>
      </table></div>
    </section>
  );
}

function EndOfDay({ user, branchId }) {
  const [counted, setCounted] = useState('');
  const [result, setResult] = useState(null);
  const [msg, setMsg] = useState(null);
  const close = async () => {
    setMsg(null);
    if (!window.confirm('Close the day? This cannot be undone.')) return;
    try {
      setResult(await call('/close-day', 'POST',
        { branchId, employeeId: user.employee_id, amountCounted: Number(counted) }));
    } catch (e) { setMsg({ text: e.message }); }
  };
  return (
    <section>
      <h2>End of day</h2>
      <p>1. Enter stale items in “Record waste”. 2. Count the money. 3. Close the day.
        The day cannot close while orders are still Running.</p>
      <label>Amount counted
        <input type="number" value={counted} onChange={(e) => setCounted(e.target.value)} />
      </label>
      <button onClick={close} disabled={counted === ''}>Close day</button>
      <Msg m={msg} />
      {result && (
        <dl className="result">
          <dt>Total sales</dt><dd>{money(result.total_sales)}</dd>
          <dt>Closing cash</dt><dd>{money(result.closing_cash)}</dd>
          <dt>Variance</dt><dd className={Math.abs(result.variance) > 1000 ? 'bad' : ''}>{money(result.variance)}</dd>
          {result.comments && <><dt>Note</dt><dd>{result.comments}</dd></>}
        </dl>
      )}
    </section>
  );
}

function DailyReport({ branchId }) {
  const [data, setData] = useState({ reports: [], breakdown: [] });
  const [msg, setMsg] = useState(null);
  useEffect(() => {
    call(`/reports/${branchId}?type=Daily`).then(setData).catch((e) => setMsg({ text: e.message }));
  }, [branchId]);
  return (
    <section>
      <h2>Daily reports</h2>
      <Msg m={msg} />
      <div className="scroll"><table>
        <thead><tr><th>Date</th><th>Opening</th><th>Sales</th><th>Closing cash</th><th>Variance</th><th>Closed by</th><th>Comment</th></tr></thead>
        <tbody>{data.reports.map((r) => (
          <tr key={r.report_id}><td>{day(r.report_date)}</td><td>{money(r.opening_balance)}</td>
            <td>{money(r.total_sales)}</td><td>{money(r.closing_cash)}</td>
            <td>{money(r.variance)}</td><td>{r.closed_by ?? 'Open'}</td><td>{r.comments}</td></tr>
        ))}</tbody>
      </table></div>
      <h3>Sales by payment method</h3>
      <Grid rows={data.breakdown} />
    </section>
  );
}

function MonthlyReport({ user, branchId }) {
  const [list, setList] = useState([]);
  const [msg, setMsg] = useState(null);
  const load = useCallback(() =>
    call(`/reports/${branchId}?type=Monthly`).then((d) => setList(d.reports)).catch((e) => setMsg({ text: e.message })), [branchId]);
  useEffect(() => { load(); }, [load]);
  const close = async () => {
    setMsg(null);
    if (!window.confirm('Run the monthly close for this branch?')) return;
    try { await call('/close-month', 'POST', { branchId, employeeId: user.employee_id }); await load(); setMsg({ ok: true, text: 'Month closed.' }); }
    catch (e) { setMsg({ text: e.message }); }
  };
  return (
    <section>
      <h2>Monthly report</h2>
      <p>Close today’s day first. A branch can be closed once every 30 days.</p>
      <button onClick={close}>Close the month</button>
      <Msg m={msg} />
      <div className="scroll"><table>
        <thead><tr><th>Date</th><th>Sales</th><th>Salaries</th><th>Inventory</th><th>Closing balance</th><th>Profit</th></tr></thead>
        <tbody>{list.map((r) => {
          const profit = Number(r.total_sales) - Number(r.salary_expense) - Number(r.inventory_expense);
          return (
            <tr key={r.report_id}><td>{day(r.report_date)}</td><td>{money(r.total_sales)}</td>
              <td>{money(r.salary_expense)}</td><td>{money(r.inventory_expense)}</td>
              <td>{money(r.closing_cash)}</td>
              <td className={profit < 0 ? 'bad' : ''}>{money(profit)}</td></tr>
          );
        })}</tbody>
      </table></div>
      {!list.length && <p className="empty">No monthly close yet.</p>}
    </section>
  );
}

function MenuAdmin({ user }) {
  const blank = { item_id: '', item_name: '', category: 'Hot Coffees', description: '', base_price: '', large_price: '' };
  const [items, setItems] = useState([]);
  const [form, setForm] = useState(blank);
  const [editing, setEditing] = useState(false);
  const [msg, setMsg] = useState(null);
  const load = () => call('/menu').then(setItems).catch((e) => setMsg({ text: e.message }));
  useEffect(() => { load(); }, []);
  const set = (k) => (e) => setForm({ ...form, [k]: e.target.value });
  const save = async () => {
    setMsg(null);
    try {
      const body = { ...form, employeeId: user.employee_id };
      if (editing) await call(`/menu/${form.item_id}`, 'PUT', body);
      else await call('/menu', 'POST', body);
      setForm(blank); setEditing(false); await load();
      setMsg({ ok: true, text: 'Menu saved.' });
    } catch (e) { setMsg({ text: e.message }); }
  };
  const dessert = form.category === 'Desserts';
  return (
    <section>
      <h2>Menu</h2>
      <p>Items that were ordered can’t be deleted. To retire one, stop adding it to stock sheets.</p>
      <div className="form">
        <label>Item ID (1xx hot, 2xx cold, 3xx other, 4xx dessert)
          <input type="number" value={form.item_id} onChange={set('item_id')} disabled={editing} /></label>
        <label>Name<input value={form.item_name} onChange={set('item_name')} /></label>
        <label>Category
          <select value={form.category} onChange={set('category')} disabled={editing}>
            {['Hot Coffees', 'Cold Coffees', 'Other Drinks', 'Desserts'].map((c) => <option key={c}>{c}</option>)}
          </select></label>
        <label>{dessert ? 'Price' : 'Small price'}<input type="number" value={form.base_price} onChange={set('base_price')} /></label>
        {!dessert && <label>Large price<input type="number" value={form.large_price || ''} onChange={set('large_price')} /></label>}
        <label>Description<input value={form.description || ''} onChange={set('description')} /></label>
        <button onClick={save}>{editing ? 'Save changes' : 'Add item'}</button>
        {editing && <button className="ghost" onClick={() => { setForm(blank); setEditing(false); }}>Cancel</button>}
      </div>
      <Msg m={msg} />
      <div className="scroll"><table>
        <thead><tr><th>ID</th><th>Name</th><th>Category</th><th>Small / price</th><th>Large</th><th></th></tr></thead>
        <tbody>{items.map((i) => (
          <tr key={i.item_id}><td>{i.item_id}</td><td>{i.item_name}</td><td>{i.category}</td>
            <td>{money(i.base_price)}</td><td>{money(i.large_price)}</td>
            <td><button className="ghost" onClick={() => { setForm({ ...i, description: i.description || '' }); setEditing(true); window.scrollTo(0, 0); }}>Edit</button></td></tr>
        ))}</tbody>
      </table></div>
    </section>
  );
}

function Employees({ user, branchId, locations }) {
  const blank = { name: '', cnic: '', phone: '', address: '', emergency_contact: '', role: 'Cashier',
    shift_start_time: '09:00', shift_end_time: '17:00', location_id: branchId };
  const [list, setList] = useState([]);
  const [form, setForm] = useState(blank);
  const [msg, setMsg] = useState(null);
  const load = useCallback(() =>
    call(`/employees${user.role === 'Admin' ? '' : `?branch=${branchId}`}`).then(setList).catch((e) => setMsg({ text: e.message })),
    [branchId, user.role]);
  useEffect(() => { load(); setForm((f) => ({ ...f, location_id: branchId })); }, [load, branchId]);
  const set = (k) => (e) => setForm({ ...form, [k]: e.target.value });
  const add = async () => {
    setMsg(null);
    try {
      await call('/employees', 'POST', { ...form, employeeId: user.employee_id });
      setForm({ ...blank, location_id: branchId }); await load(); setMsg({ ok: true, text: 'Employee added.' });
    } catch (e) { setMsg({ text: e.message }); }
  };
  const toggle = async (e) => {
    try {
      await call(`/employees/${e.employee_id}`, 'PUT', {
        employeeId: user.employee_id, shift_start_time: e.shift_start_time, shift_end_time: e.shift_end_time,
        status: e.status === 'Active' ? 'Inactive' : 'Active' });
      await load();
    } catch (err) { setMsg({ text: err.message }); }
  };
  return (
    <section>
      <h2>Employees</h2>
      <p>Salary is set from the role: Manager 50,000, Cashier and Barista 35,000, Admin 0.</p>
      <div className="form">
        <label>Name<input value={form.name} onChange={set('name')} /></label>
        <label>CNIC<input value={form.cnic} onChange={set('cnic')} maxLength={13} /></label>
        <label>Phone (11 digits, starts with 0)<input value={form.phone} onChange={set('phone')} maxLength={11} /></label>
        <label>Emergency contact<input value={form.emergency_contact} onChange={set('emergency_contact')} maxLength={11} /></label>
        <label>Address<input value={form.address} onChange={set('address')} /></label>
        <label>Role<select value={form.role} onChange={set('role')}>
          {['Manager', 'Cashier', 'Barista'].concat(user.role === 'Admin' ? ['Admin'] : []).map((r) => <option key={r}>{r}</option>)}</select></label>
        <label>Shift start<input type="time" value={form.shift_start_time} onChange={set('shift_start_time')} /></label>
        <label>Shift end<input type="time" value={form.shift_end_time} onChange={set('shift_end_time')} /></label>
        {user.role === 'Admin' && (
          <label>Branch<select value={form.location_id} onChange={set('location_id')}>
            {locations.map((l) => <option key={l.location_id} value={l.location_id}>{branchName(l)}</option>)}</select></label>)}
        <button onClick={add}>Add employee</button>
      </div>
      <Msg m={msg} />
      <div className="scroll"><table>
        <thead><tr><th>ID</th><th>Name</th><th>Role</th><th>Salary</th><th>Shift</th><th>Branch</th><th>Status</th><th></th></tr></thead>
        <tbody>{list.map((e) => (
          <tr key={e.employee_id}><td>{e.employee_id}</td><td>{e.name}</td><td>{e.role}</td><td>{money(e.salary)}</td>
            <td>{String(e.shift_start_time).slice(0, 5)}–{String(e.shift_end_time).slice(0, 5)}</td>
            <td>{e.location_id}</td><td>{e.status}</td>
            <td><button className="ghost" onClick={() => toggle(e)}>{e.status === 'Active' ? 'Deactivate' : 'Activate'}</button></td></tr>
        ))}</tbody>
      </table></div>
    </section>
  );
}

function AdminOverview() {
  const [d, setD] = useState(null);
  const [msg, setMsg] = useState(null);
  useEffect(() => { call('/admin/overview').then(setD).catch((e) => setMsg({ text: e.message })); }, []);
  if (!d) return <section><h2>Overview</h2><Msg m={msg} /></section>;
  return (
    <section>
      <h2>All branches today</h2>
      <h3>Sales today</h3><Grid rows={d.salesToday} />
      <h3>Low or sold-out stock</h3><Grid rows={d.lowStock} />
      <h3>Best sellers, last 7 days</h3><Grid rows={d.bestSellers} />
    </section>
  );
}

const branchName = (l) => l.name || l.location_name || l.branch_name || `Branch ${l.location_id}`;

export default function Member3Dashboard({ user }) {
  const isAdmin = user.role === 'Admin';
  const [locations, setLocations] = useState([]);
  const [branchId, setBranchId] = useState(user.location_id);
  const tabs = [
    ['start', 'Start of day', ['Manager', 'Barista', 'Admin']],
    ['stock', 'Stock sheet', ['Manager', 'Barista', 'Admin']],
    ['waste', 'Record waste', ['Manager', 'Barista', 'Admin']],
    ['end', 'End of day', ['Manager', 'Barista', 'Admin']],
    ['daily', 'Daily report', ['Manager', 'Admin']],
    ['monthly', 'Monthly report', ['Manager', 'Admin']],
    ['employees', 'Employees', ['Manager', 'Admin']],
    ['menu', 'Menu', ['Admin']],
    ['overview', 'Overview', ['Admin']],
  ].filter(([, , roles]) => roles.includes(user.role));
  const [tab, setTab] = useState(tabs[0]?.[0]);
  useEffect(() => { if (isAdmin) call('/locations').then(setLocations).catch(() => {}); }, [isAdmin]);

  return (
    <div className="m3">
      <header>
        <nav aria-label="Manager screens">
          {tabs.map(([k, label]) => (
            <button key={k} className={tab === k ? 'tab on' : 'tab'} onClick={() => setTab(k)}>{label}</button>
          ))}
        </nav>
        {isAdmin && (
          <label className="branch">Branch
            <select value={branchId} onChange={(e) => setBranchId(Number(e.target.value))}>
              {locations.map((l) => <option key={l.location_id} value={l.location_id}>{branchName(l)}</option>)}
            </select></label>
        )}
      </header>
      <main key={`${tab}-${branchId}`}>
        {tab === 'start' && <StartOfDay user={user} branchId={branchId} />}
        {tab === 'stock' && <StockSheet user={user} branchId={branchId} />}
        {tab === 'waste' && <StockSheet user={user} branchId={branchId} mode="waste" />}
        {tab === 'end' && <EndOfDay user={user} branchId={branchId} />}
        {tab === 'daily' && <DailyReport branchId={branchId} />}
        {tab === 'monthly' && <MonthlyReport user={user} branchId={branchId} />}
        {tab === 'employees' && <Employees user={user} branchId={branchId} locations={locations} />}
        {tab === 'menu' && isAdmin && <MenuAdmin user={user} />}
        {tab === 'overview' && isAdmin && <AdminOverview />}
      </main>
    </div>
  );
}
