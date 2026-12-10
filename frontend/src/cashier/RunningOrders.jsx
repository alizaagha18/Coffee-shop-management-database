import { useEffect, useState } from 'react';
import { api } from '../api';
import { pkr } from '../format';

export default function RunningOrders({ user, go }) {
  const [orders, setOrders] = useState([]);
  const [error, setError] = useState('');

  async function load() {
    try {
      setOrders(await api(`/orders/running?location_id=${user.location_id}`));
      setError('');
    } catch (e) { setError(e.message); }
  }

  useEffect(() => {
    load();
    const t = setInterval(load, 15000); // refresh every 15 s
    return () => clearInterval(t);
  }, []);

  return (
    <>
      <h2>Running orders</h2>
      {error && <div className="error">{error}</div>}
      {orders.length === 0 ? (
        <p className="muted">No open orders. Use "New order" to start one.</p>
      ) : (
        <table>
          <thead>
            <tr>
              <th>#</th><th>Type</th><th>Table / customer</th><th>Items</th>
              <th>Total</th><th>Waiting</th><th></th>
            </tr>
          </thead>
          <tbody>
            {orders.map((o) => (
              <tr key={o.order_id}>
                <td>{o.order_id}</td>
                <td><span className="pill">{o.order_type}</span></td>
                <td>
                  {o.order_type === 'Dine-in'
                    ? `Table ${o.table_number}`
                    : `${o.customer_name} · ${o.customer_phone}`}
                </td>
                <td>{o.item_count}</td>
                <td>{pkr(o.total_amount)}</td>
                <td className={o.minutes_waiting >= 15 ? 'late' : ''}>{o.minutes_waiting} min</td>
                <td>
                  <div className="row" style={{ margin: 0 }}>
                    <button className="small" onClick={() => go('edit', o.order_id)}>Add items</button>
                    <button className="primary small" disabled={o.item_count === 0}
                            onClick={() => go('pay', o.order_id)}>Pay</button>
                    <button className="danger small" onClick={() => go('cancel', o.order_id)}>Cancel</button>
                  </div>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </>
  );
}
