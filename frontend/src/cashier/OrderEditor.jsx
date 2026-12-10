import { useEffect, useState } from 'react';
import { api } from '../api';
import { pkr } from '../format';

const CATEGORIES = ['Hot Coffees', 'Cold Coffees', 'Other Drinks', 'Desserts'];

function MenuRow({ item, onAdd }) {
  const dessert = item.category === 'Desserts';
  const [size, setSize] = useState(dessert ? 'Regular' : 'Small');
  const [qty, setQty] = useState(1);
  return (
    <tr>
      <td>{item.item_name}</td>
      <td>
        {dessert ? (
          pkr(item.base_price)
        ) : (
          <select value={size} onChange={(e) => setSize(e.target.value)}>
            <option value="Small">Small · {pkr(item.base_price)}</option>
            {item.large_price && <option value="Large">Large · {pkr(item.large_price)}</option>}
          </select>
        )}
      </td>
      <td>
        <input type="number" min="1" value={qty} style={{ width: 60 }}
               onChange={(e) => setQty(Math.max(1, Number(e.target.value)))} />
      </td>
      <td><button className="primary small" onClick={() => onAdd(item.item_id, size, qty)}>Add</button></td>
    </tr>
  );
}

export default function OrderEditor({ orderId, go }) {
  const [data, setData] = useState(null);   // { order, items }
  const [menu, setMenu] = useState([]);
  const [discount, setDiscount] = useState('');
  const [error, setError] = useState('');

  async function load() {
    const d = await api(`/orders/${orderId}`);
    setData(d);
    setDiscount(String(Number(d.order.discount_amount || 0)));
    setMenu(await api(`/menu/available?location_id=${d.order.location_id}`));
  }
  useEffect(() => { load().catch((e) => setError(e.message)); }, [orderId]);

  // run an action, show any server message, then refresh
  async function act(fn) {
    setError('');
    try { await fn(); await load(); } catch (e) { setError(e.message); }
  }
  const add = (item_id, size, quantity) =>
    act(() => api(`/orders/${orderId}/items`, { method: 'POST', body: { item_id, size, quantity } }));
  const remove = (item_id, size, quantity) =>
    act(() => api(`/orders/${orderId}/items/remove`, { method: 'POST', body: { item_id, size, quantity } }));
  const applyDiscount = () =>
    act(() => api(`/orders/${orderId}/discount`, { method: 'POST', body: { amount: Number(discount || 0) } }));

  if (!data) return error ? <div className="error">{error}</div> : <p>Loading...</p>;
  const { order, items } = data;
  const subtotal = items.reduce((s, i) => s + Number(i.line_total), 0);
  const running = order.order_status === 'Running';

  return (
    <>
      <h2>
        Order #{order.order_id} · {order.order_type}
        {order.table_number ? ` · Table ${order.table_number}` : ''}
      </h2>
      {!running && <div className="error">This order is {order.order_status} and can no longer be changed.</div>}
      {error && <div className="error">{error}</div>}

      <div className="split">
        <div className="card">
          <h3 style={{ marginTop: 0 }}>Menu (available today)</h3>
          {menu.length === 0 && <p className="muted">No items on today's stock sheet. Ask a manager to run start of day.</p>}
          {CATEGORIES.map((cat) => {
            const rows = menu.filter((m) => m.category === cat);
            if (!rows.length) return null;
            return (
              <div key={cat}>
                <h4>{cat}</h4>
                <table>
                  <tbody>
                    {rows.map((m) => <MenuRow key={m.item_id} item={m} onAdd={add} />)}
                  </tbody>
                </table>
              </div>
            );
          })}
        </div>

        <div className="card">
          <h3 style={{ marginTop: 0 }}>This order</h3>
          {items.length === 0 ? <p className="muted">No items yet.</p> : (
            <table>
              <tbody>
                {items.map((i) => (
                  <tr key={i.item_id + i.size}>
                    <td>{i.quantity} × {i.item_name} <span className="pill">{i.size}</span></td>
                    <td>{pkr(i.line_total)}</td>
                    <td>
                      <button className="small" disabled={!running}
                              onClick={() => remove(i.item_id, i.size, 1)}>−1</button>{' '}
                      <button className="danger small" disabled={!running}
                              onClick={() => remove(i.item_id, i.size, i.quantity)}>✕</button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
          <p>Items: {pkr(subtotal)}</p>
          <div className="row">
            <label>Discount (Rs)</label>
            <input type="number" min="0" value={discount} style={{ width: 90 }}
                   onChange={(e) => setDiscount(e.target.value)} />
            <button className="small" disabled={!running} onClick={applyDiscount}>Apply</button>
          </div>
          <p className="big">{pkr(order.total_amount)}</p>
          <p className="muted">Tax is added at payment (Cash 14%, Card 8%, Online 8%).</p>
          <div className="row">
            <button className="primary" disabled={!running || items.length === 0}
                    onClick={() => go('pay', order.order_id)}>Pay</button>
            <button className="danger" disabled={!running}
                    onClick={() => go('cancel', order.order_id)}>Cancel order</button>
            <button onClick={() => go('running')}>Back</button>
          </div>
        </div>
      </div>
    </>
  );
}
